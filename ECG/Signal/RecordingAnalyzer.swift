import Foundation

/// Every number the rules use, in one place.
/// Placeholders until RSAB and the team agree on them. When in doubt, a rule says unsure.
nonisolated struct AnalysisThresholds: Sendable {
    /// Heart-rate change from the baseline that means abnormal.
    var heartRateAlert = 0.20
    /// Heart-rate change from the baseline that means unsure.
    var heartRateBorderline = 0.15
    /// Rise in beat-to-beat variability over the baseline's that means unsure (0.10 is 10 points).
    var variabilityBorderline = 0.10
    /// Rise that means abnormal.
    var variabilityAlert = 0.20
    /// Average-beat correlation with the baseline below which the result is unsure.
    var shapeBorderline = 0.85
    /// Below this, abnormal.
    var shapeAlert = 0.70
    /// A stretch outside the usual range counts only if it lasts this long, in seconds.
    var segmentMinimumSeconds = 5.0
    /// Stretches closer than this merge, in seconds.
    var segmentMergeGap = 2.0
    /// Stretches outside the usual range totalling this many seconds mean unsure.
    var segmentUnsureSeconds = 5.0
    /// Stretches outside the alert band totalling this many seconds mean abnormal.
    var segmentAlertSeconds = 10.0
    /// The length of the heartbeat close-up, in seconds.
    var closeUpSeconds = 6.0

    static let placeholder = AnalysisThresholds()
}

nonisolated struct AnalysisResult: Sendable {
    let status: RecordingStatus
    let heartRate: Int
    /// Doctor-only.
    let reasons: [String]
}

/// Turns a checked recording into a result. The rules today; the ML model later, behind the same protocol.
/// Implementations must do heavy work off the caller's actor: with approachable concurrency a
/// nonisolated async func runs on the caller's actor, so hop explicitly, as `RuleBasedAnalyzer` does
/// with `Task.detached`.
nonisolated protocol RecordingAnalyzer: Sendable {
    /// Saved with each result, so the doctor knows which analysis produced it.
    var version: String { get }
    func analyze(_ recording: ECGRecording, quality: QualityReport, baseline: Baseline) async -> AnalysisResult
}

/// Stage one stores signals without making a clinical comparison or claiming a model result.
nonisolated struct CaptureOnlyAnalyzer: RecordingAnalyzer {
    var version: String { "capture-only/1" }

    func analyze(_ recording: ECGRecording, quality: QualityReport, baseline: Baseline) async -> AnalysisResult {
        AnalysisResult(status: .notAnalyzed, heartRate: 0, reasons: [])
    }
}

/// Prototype rules standing in for the ML model. Biased towards sensitivity: anything uncertain
/// becomes unsure, which tells the parent to contact the doctor. The worst status from all rules wins.
nonisolated struct RuleBasedAnalyzer: RecordingAnalyzer {
    var thresholds = AnalysisThresholds.placeholder

    var version: String { "Prototype rules 0.2" }

    /// Runs off the main actor: a 5-minute vest recording takes a moment.
    func analyze(_ recording: ECGRecording, quality: QualityReport, baseline: Baseline) async -> AnalysisResult {
        let analyzer = self
        return await Task.detached(priority: .userInitiated) {
            analyzer.result(for: recording, quality: quality, baseline: baseline)
        }.value
    }

    func result(for recording: ECGRecording, quality: QualityReport, baseline: Baseline) -> AnalysisResult {
        let beats = quality.beats
        let heartRate = Int((recording.deviceInterpretation?.heartRate ?? beats.heartRate ?? 0).rounded())
        var status = RecordingStatus.noChange
        var reasons: [String] = []

        // 1. The device's own reading.
        if let interpretation = recording.deviceInterpretation {
            reasons.append(String(localized: "\(recording.device.title) classification: \(interpretation.rhythm.doctorDescription)"))
            switch interpretation.rhythm {
            case .sinusRhythm:
                break
            case .atrialFibrillation:
                status = .abnormal
            case .inconclusiveLowHeartRate, .inconclusiveHighHeartRate, .inconclusivePoorReading, .inconclusiveOther, .notSet:
                status = .unsure
            }
        }

        // 2. Heart rate against the baseline.
        if baseline.heartRate > 0 {
            reasons.append(HeartRateComparison.reason(heartRate, baseline: baseline.heartRate))
            let change = abs(HeartRateComparison.change(heartRate, baseline: baseline.heartRate))
            if change >= thresholds.heartRateAlert {
                status = worse(status, .abnormal)
                reasons.append(String(localized: "Heart-rate change is above the \(Self.percent(thresholds.heartRateAlert))% alert threshold"))
            } else if change >= thresholds.heartRateBorderline {
                status = worse(status, .unsure)
                reasons.append(String(localized: "Heart-rate change is close to the alert threshold (\(Self.percent(thresholds.heartRateBorderline))–\(Self.percent(thresholds.heartRateAlert))%)"))
            }
        }

        if let variability = beats.rhythmVariability {
            reasons.append(String(localized: "\(beats.beatCount) beats detected, beat-to-beat variability \(Self.percent(variability))%"))
        }

        // 3 and 4. Rhythm and beat shape against the baseline recording, on a lead both have.
        if let comparison = BaselineComparison.make(recording: recording, quality: quality, baseline: baseline) {
            let lead = comparison.lead.rawValue
            reasons.append(String(localized: "Lead \(lead): beat-to-beat variability \(Self.percent(comparison.variability))% vs baseline \(Self.percent(comparison.baselineVariability))%"))
            let rise = comparison.variability - comparison.baselineVariability
            if rise >= thresholds.variabilityAlert {
                status = worse(status, .abnormal)
                reasons.append(String(localized: "Rhythm is much less regular than the baseline"))
            } else if rise >= thresholds.variabilityBorderline {
                status = worse(status, .unsure)
                reasons.append(String(localized: "Rhythm is less regular than the baseline"))
            }
            reasons.append(String(localized: "Lead \(lead): beat shape matches the baseline at \(Self.percent(comparison.shapeSimilarity))%"))
            if comparison.shapeSimilarity < thresholds.shapeAlert {
                status = worse(status, .abnormal)
                reasons.append(String(localized: "Beat shape is very different from the baseline"))
            } else if comparison.shapeSimilarity < thresholds.shapeBorderline {
                status = worse(status, .unsure)
                reasons.append(String(localized: "Beat shape differs from the baseline"))
            }
        }

        // 5. Stretches of the recording outside the usual heart rate.
        if baseline.heartRate > 0 {
            let findings = RecordingFindings.make(recording: recording, quality: quality, baseline: baseline, thresholds: thresholds)
            let usual = findings.segments.reduce(0) { $0 + ($1.end - $1.start) }
            let alertRange = Self.band(around: baseline.heartRate, fraction: thresholds.heartRateAlert)
            let alert = RecordingFindings.segments(in: findings.heartRateSeries, outside: alertRange, thresholds: thresholds)
                .reduce(0) { $0 + ($1.end - $1.start) }
            if usual > 0 {
                reasons.append(String(localized: "\(Int(usual.rounded())) s of the recording was outside the usual heart-rate range, \(Int(alert.rounded())) s outside the alert band"))
            }
            if alert >= thresholds.segmentAlertSeconds {
                status = worse(status, .abnormal)
                reasons.append(String(localized: "Heart rate was outside the alert band for \(Int(alert.rounded())) s"))
            } else if usual >= thresholds.segmentUnsureSeconds {
                status = worse(status, .unsure)
                reasons.append(String(localized: "Heart rate was outside the usual range for \(Int(usual.rounded())) s"))
            }
        }

        return AnalysisResult(status: status, heartRate: heartRate, reasons: reasons)
    }

    /// The baseline heart rate ± `fraction`.
    static func band(around heartRate: Int, fraction: Double) -> ClosedRange<Double> {
        let center = Double(heartRate)
        return center * (1 - fraction)...center * (1 + fraction)
    }

    private static func percent(_ value: Double) -> Int {
        Int((value * 100).rounded())
    }

    private func worse(_ a: RecordingStatus, _ b: RecordingStatus) -> RecordingStatus {
        a.severity >= b.severity ? a : b
    }
}

/// Rhythm and beat shape of a recording next to the baseline recording, on one lead both have.
nonisolated struct BaselineComparison: Sendable {
    let lead: ECGLead
    let variability: Double
    let baselineVariability: Double
    /// Correlation of the two average beats (−1…1).
    let shapeSimilarity: Double

    /// Nil when the baseline has no recording or no usable lead is shared.
    static func make(recording: ECGRecording, quality: QualityReport, baseline: Baseline) -> BaselineComparison? {
        guard let reference = baseline.recording else { return nil }
        var candidates: [ECGLead] = []
        for lead in [quality.bestLead].compactMap({ $0 }) + ECGLead.preference where !candidates.contains(lead) {
            candidates.append(lead)
        }
        for lead in candidates where quality.channelQuality[lead] == .usable {
            guard let channel = recording.channel(lead), let referenceChannel = reference.channel(lead) else { continue }
            let beats = BeatDetector.analyze(channel.waveform.samples, sampleRate: channel.waveform.sampleRate)
            let referenceBeats = BeatDetector.analyze(referenceChannel.waveform.samples, sampleRate: referenceChannel.waveform.sampleRate)
            guard let variability = beats.rhythmVariability,
                  let baselineVariability = referenceBeats.rhythmVariability,
                  let shape = beats.averageBeat,
                  let baselineShape = referenceBeats.averageBeat else { continue }
            return BaselineComparison(
                lead: lead,
                variability: variability,
                baselineVariability: baselineVariability,
                shapeSimilarity: BeatShape.similarity(shape, baselineShape)
            )
        }
        return nil
    }
}

nonisolated enum HeartRateComparison {
    static func change(_ heartRate: Int, baseline: Int) -> Double {
        guard baseline > 0 else { return 0 }
        return Double(heartRate - baseline) / Double(baseline)
    }

    static func reason(_ heartRate: Int, baseline: Int) -> String {
        let percent = Int((change(heartRate, baseline: baseline) * 100).rounded())
        let signed = percent > 0 ? "+\(percent)" : "\(percent)"
        return String(localized: "Heart rate \(heartRate) bpm vs baseline \(baseline) bpm (\(signed)%)")
    }
}
