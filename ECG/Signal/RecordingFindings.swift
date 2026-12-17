import Foundation

/// What was seen in a recording, for the parent's result screen: the heart rate over time against
/// the child's usual range, the stretches outside it, and a close-up of the heartbeat.
/// Pure and cheap to recompute from the stored recording, so it is never saved. Callers run `make`
/// off the main actor.
nonisolated struct RecordingFindings: Sendable {
    enum Direction: Sendable {
        case faster
        case slower
    }

    /// A stretch of the recording outside the usual range, in seconds from the start.
    struct Segment: Sendable {
        var start: Double
        var end: Double
        var direction: Direction
    }

    /// A short window of one lead for the heartbeat close-up.
    struct CloseUp: Sendable {
        var lead: ECGLead
        /// Seconds from the start of the recording.
        var start: Double
        var sampleRate: Double
        var samples: [Float]
        /// R peaks inside the window, in seconds from `start`.
        var rPeakTimes: [Double]
    }

    /// One point per beat after the first: the time of the beat and the smoothed heart rate.
    var heartRateSeries: [(time: Double, bpm: Double)]
    /// The baseline heart rate ± `heartRateBorderline`. Nil without a baseline heart rate.
    var usualRange: ClosedRange<Double>?
    var segments: [Segment]
    /// The recording's length in seconds.
    var duration: Double
    var closeUp: CloseUp?
    /// The baseline recording's average beat on the close-up's lead, in mV.
    var usualBeat: [Double]?
    var usualBeatSampleRate: Double?

    /// Beats whose heart rate is smoothed together (a running median over this many beats).
    private static let smoothingBeats = 5
    /// A segment covering at least this much of the recording is "throughout".
    private static let throughoutFraction = 0.9

    static func make(
        recording: ECGRecording,
        quality: QualityReport,
        baseline: Baseline,
        thresholds: AnalysisThresholds = .placeholder
    ) -> RecordingFindings {
        let duration = recording.duration
        let range = baseline.heartRate > 0
            ? RuleBasedAnalyzer.band(around: baseline.heartRate, fraction: thresholds.heartRateBorderline)
            : nil
        let empty = RecordingFindings(heartRateSeries: [], usualRange: range, segments: [], duration: duration, closeUp: nil, usualBeat: nil, usualBeatSampleRate: nil)

        guard let channel = quality.bestLead.flatMap({ recording.channel($0) }) ?? recording.primaryChannel else { return empty }
        let sampleRate = channel.waveform.sampleRate
        // The quality report's beats are the best lead's; analyse again only for the fallback lead.
        let beats = quality.bestLead == channel.lead
            ? quality.beats
            : BeatDetector.analyze(channel.waveform.samples, sampleRate: sampleRate)

        let series = heartRateSeries(rPeaks: beats.rPeaks, sampleRate: sampleRate)
        let segments = range.map { segments(in: series, outside: $0, thresholds: thresholds) } ?? []

        var closeUpStart = segments.first.map { $0.start + 1 } ?? duration / 2
        closeUpStart = max(0, min(closeUpStart, duration - thresholds.closeUpSeconds))
        let closeUp = closeUp(channel: channel, rPeaks: beats.rPeaks, start: closeUpStart, seconds: thresholds.closeUpSeconds)

        var usualBeat: [Double]?
        var usualBeatSampleRate: Double?
        if let reference = baseline.recording?.channel(channel.lead) {
            let analysis = BeatDetector.analyze(reference.waveform.samples, sampleRate: reference.waveform.sampleRate)
            usualBeat = analysis.averageBeat
            usualBeatSampleRate = analysis.averageBeat == nil ? nil : reference.waveform.sampleRate
        }

        return RecordingFindings(
            heartRateSeries: series,
            usualRange: range,
            segments: segments,
            duration: duration,
            closeUp: closeUp,
            usualBeat: usualBeat,
            usualBeatSampleRate: usualBeatSampleRate
        )
    }

    /// Heart rate at each beat (60 / the interval to the previous beat), smoothed with a running median.
    static func heartRateSeries(rPeaks: [Int], sampleRate: Double) -> [(time: Double, bpm: Double)] {
        guard sampleRate > 0, rPeaks.count >= 2 else { return [] }
        var raw: [(time: Double, bpm: Double)] = []
        for (previous, peak) in zip(rPeaks, rPeaks.dropFirst()) where peak > previous {
            raw.append((time: Double(peak) / sampleRate, bpm: 60 * sampleRate / Double(peak - previous)))
        }
        let reach = smoothingBeats / 2
        return raw.indices.map { index in
            let window = raw[max(0, index - reach)...min(raw.count - 1, index + reach)].map(\.bpm).sorted()
            return (time: raw[index].time, bpm: window[window.count / 2])
        }
    }

    /// Stretches where the rate is outside `range`, each at least `segmentMinimumSeconds` long,
    /// after merging same-direction stretches less than `segmentMergeGap` apart.
    static func segments(
        in series: [(time: Double, bpm: Double)],
        outside range: ClosedRange<Double>,
        thresholds: AnalysisThresholds
    ) -> [Segment] {
        var stretches: [Segment] = []
        var current: Segment?
        for point in series {
            let direction: Direction? = point.bpm > range.upperBound ? .faster : (point.bpm < range.lowerBound ? .slower : nil)
            if let direction, var open = current, open.direction == direction {
                open.end = point.time
                current = open
            } else {
                if let open = current { stretches.append(open) }
                current = direction.map { Segment(start: point.time, end: point.time, direction: $0) }
            }
        }
        if let open = current { stretches.append(open) }

        var merged: [Segment] = []
        for stretch in stretches {
            if var last = merged.last, last.direction == stretch.direction, stretch.start - last.end < thresholds.segmentMergeGap {
                last.end = stretch.end
                merged[merged.count - 1] = last
            } else {
                merged.append(stretch)
            }
        }
        return merged.filter { $0.end - $0.start >= thresholds.segmentMinimumSeconds }
    }

    private static func closeUp(channel: ECGChannel, rPeaks: [Int], start: Double, seconds: Double) -> CloseUp? {
        let sampleRate = channel.waveform.sampleRate
        let samples = channel.waveform.samples
        let first = Int((start * sampleRate).rounded())
        let last = min(first + Int((seconds * sampleRate).rounded()), samples.count)
        guard first >= 0, first < last else { return nil }
        let peakTimes = rPeaks.filter { $0 >= first && $0 < last }.map { Double($0 - first) / sampleRate }
        return CloseUp(lead: channel.lead, start: start, sampleRate: sampleRate, samples: Array(samples[first..<last]), rPeakTimes: peakTimes)
    }

    // MARK: Summary

    /// The one sentence for parents. A draft until RSAB doctors approve the wording.
    func summary(childName: String, status: RecordingStatus) -> String {
        guard usualRange != nil else {
            return CareContent.findingsCompared(childName: childName).text
        }
        guard let first = segments.first else {
            return status == .noChange
                ? CareContent.findingsStayedInRange(childName: childName).text
                : CareContent.findingsShapeDifferent(childName: childName).text
        }
        let faster = first.direction == .faster
        let covered = segments.reduce(0) { $0 + ($1.end - $1.start) }
        if duration > 0, covered / duration >= Self.throughoutFraction {
            return CareContent.findingsThroughout(childName: childName, faster: faster).text
        }
        let start = Self.clock(first.start)
        let end = Self.clock(first.end)
        if segments.count == 1 {
            return CareContent.findingsOneSegment(childName: childName, start: start, end: end, faster: faster).text
        }
        return CareContent.findingsSeveralSegments(childName: childName, start: start, end: end, faster: faster, more: segments.count - 1).text
    }

    /// Seconds as m:ss.
    static func clock(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds.rounded()))
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }
}
