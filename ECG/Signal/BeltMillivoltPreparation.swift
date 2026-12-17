import Foundation

/// Turns a saved belt recording into millivolts.
/// The saved recording stays ADC counts. Analysis and Full recording each take a copy.
///
/// The scale and the filter order are the chest-belt paper's SciPy pipeline at 800 Hz:
/// counts × 0.0817×10⁻³ mV, then mean removal, a 2nd-order Butterworth high-pass at
/// 0.56 Hz, a 50 Hz notch with Q = 50, and a 2nd-order Butterworth low-pass at 30 Hz.
/// Each filter is zero-phase, the same forward-backward pass as `scipy.signal.filtfilt`.
nonisolated enum BeltMillivolts {
    /// ADS1293 high-resolution LSB at 2.4 V and gain 3.5: 2.4 / (3.5 × 2²³) volts.
    static let millivoltsPerCount = 0.0817e-3
    static let sampleRateHertz = 800.0
    /// A capture more than 10% away from 800 Hz is missing packets. 373 Hz fails.
    static let acceptedRateFraction = 0.10
    /// Span after the dry-electrode offset is removed. A seated lead is about a millivolt.
    /// A saturated lead from the belt is tens or hundreds of millivolts.
    static let maximumSpanMillivolts = 10.0

    static func isBeltCapture(_ recording: ECGRecording) -> Bool {
        recording.deviceModel == "RCBE belt" && recording.acquisition?.unit == "ADC counts"
    }

    /// A hospital or simulator recording is returned unchanged.
    /// A belt recording becomes a millivolt copy, or nil when the capture cannot be scored.
    static func forAnalysis(_ recording: ECGRecording) -> ECGRecording? {
        guard isBeltCapture(recording) else { return recording }
        guard let channels = measuredChannels(of: recording),
              channels.allSatisfy({ rateIsNearBeltClock($0.waveform.sampleRate) }),
              channels.allSatisfy({ spanMillivolts($0.waveform.samples) <= maximumSpanMillivolts }),
              channels.allSatisfy({ $0.waveform.samples.count > filterPad }) else { return nil }
        return filtered(channels, of: recording, sampleRate: channels[0].waveform.sampleRate)
    }

    /// Filtered millivolts. `sampleRate` is the clock the copy is drawn on, not the rate stored in the file.
    private static func filtered(_ channels: [ECGChannel], of recording: ECGRecording, sampleRate: Double) -> ECGRecording {
        var prepared = recording
        prepared.channels = channels.map { channel in
            let filtered = paperChain(counts: channel.waveform.samples)
            return ECGChannel(
                lead: channel.lead,
                waveform: Waveform(samples: filtered.map(Float.init), sampleRate: sampleRate)
            )
        }
        prepared.acquisition?.unit = "mV"
        return prepared
    }

    /// The line Full recording and Vest debug draw.
    /// A belt capture with leads I, II and V1 and enough samples is filtered on the belt's 800 Hz clock,
    /// including when the span is over 10 mV or packets were lost. Each arrived sample is one tick,
    /// so a gap closes up instead of stretching the trace.
    /// A belt capture that cannot be filtered is scaled by `millivoltsPerCount` and still drawn at 800 Hz.
    /// A Watch, CSV or synthetic recording is already in millivolts and is returned unchanged.
    /// `forAnalysis` is separate: a lossy or wide capture is still not scored.
    static func forDisplay(_ recording: ECGRecording) -> ECGRecording? {
        if isBeltCapture(recording) {
            if let channels = measuredChannels(of: recording),
               channels.allSatisfy({ $0.waveform.samples.count > filterPad }) {
                return filtered(channels, of: recording, sampleRate: sampleRateHertz)
            }
            return scaled(recording)
        }
        guard hasDrawableTrace(recording) else { return nil }
        return recording
    }

    static func rateIsNearBeltClock(_ rate: Double) -> Bool {
        abs(rate - sampleRateHertz) <= sampleRateHertz * acceptedRateFraction
    }

    /// Peak-to-peak millivolts after the constant offset is removed, before filtering.
    static func spanMillivolts(_ counts: [Float]) -> Double {
        guard !counts.isEmpty else { return .infinity }
        let scaled = counts.map { Double($0) * millivoltsPerCount }
        let middle = median(scaled)
        var low = Double.infinity
        var high = -Double.infinity
        for sample in scaled {
            let value = sample - middle
            if value < low { low = value }
            if value > high { high = value }
        }
        return high - low
    }

    /// Counts × `millivoltsPerCount`, with the offset and mains noise left in the line.
    /// The copy is still timed at 800 Hz: one arrived sample is one tick of the belt clock.
    private static func scaled(_ recording: ECGRecording) -> ECGRecording? {
        let channels = recording.channels.compactMap { channel -> ECGChannel? in
            let samples = channel.waveform.samples
            guard samples.count > 1 else { return nil }
            let millivolts = samples.map { Float(Double($0) * millivoltsPerCount) }
            return ECGChannel(
                lead: channel.lead,
                waveform: Waveform(samples: millivolts, sampleRate: sampleRateHertz)
            )
        }
        guard !channels.isEmpty else { return nil }
        var copy = recording
        copy.channels = channels
        copy.acquisition?.unit = "mV"
        return copy
    }

    private static func hasDrawableTrace(_ recording: ECGRecording) -> Bool {
        guard let waveform = recording.primaryChannel?.waveform else { return false }
        return waveform.sampleRate > 0 && waveform.samples.count > 1
    }

    private static func measuredChannels(of recording: ECGRecording) -> [ECGChannel]? {
        let channels = PhysicalBelt.leads.compactMap { recording.channel($0) }
        guard channels.count == PhysicalBelt.leads.count else { return nil }
        return channels
    }

    private static func median(_ samples: [Double]) -> Double {
        let ordered = samples.sorted()
        let middle = ordered.count / 2
        if ordered.count.isMultiple(of: 2) {
            return (ordered[middle - 1] + ordered[middle]) / 2
        }
        return ordered[middle]
    }

    /// Scale, remove the mean, then high-pass, notch, and low-pass.
    private static func paperChain(counts: [Float]) -> [Double] {
        var signal = counts.map { Double($0) * millivoltsPerCount }
        let mean = signal.reduce(0, +) / Double(signal.count)
        signal = signal.map { $0 - mean }
        signal = filtfilt(b: highPassB, a: highPassA, signal)
        signal = filtfilt(b: notchB, a: notchA, signal)
        return filtfilt(b: lowPassB, a: lowPassA, signal)
    }

    /// `scipy.signal.butter(2, 0.56, btype="high", fs=800)`.
    private static let highPassB = [0.99689481302825345, -1.9937896260565069, 0.99689481302825345]
    private static let highPassA = [1.0, -1.9937799838471344, 0.9937992682658795]
    /// `scipy.signal.iirnotch(50, 50, fs=800)`.
    private static let notchB = [0.9960883500887534, -1.8405312784398729, 0.9960883500887534]
    private static let notchA = [1.0, -1.8405312784398729, 0.99217670017750681]
    /// `scipy.signal.butter(2, 30, btype="low", fs=800)`.
    private static let lowPassB = [0.011857682643241161, 0.023715365286482323, 0.011857682643241161]
    private static let lowPassA = [1.0, -1.6692031429311929, 0.71663387350415753]
    /// SciPy's default `filtfilt` pad: three times the coefficient length.
    private static let filterPad = 9

    /// Zero-phase forward-backward filter, matching `scipy.signal.filtfilt` with odd padding.
    private static func filtfilt(b: [Double], a: [Double], _ signal: [Double]) -> [Double] {
        let extended = oddExtension(signal, n: filterPad)
        let steady = stepState(b: b, a: a)
        let forward = filter(b: b, a: a, extended, state: steady.map { $0 * extended[0] })
        let reversedForward = Array(forward.reversed())
        let backward = filter(b: b, a: a, reversedForward, state: steady.map { $0 * reversedForward[0] })
        let restored = Array(backward.reversed())
        return Array(restored[filterPad..<(restored.count - filterPad)])
    }

    /// Odd extension of `n` samples at each end. `2 * endpoint - sample`.
    private static func oddExtension(_ signal: [Double], n: Int) -> [Double] {
        var extended: [Double] = []
        extended.reserveCapacity(signal.count + 2 * n)
        let left = signal[0]
        for index in stride(from: n, through: 1, by: -1) {
            extended.append(2 * left - signal[index])
        }
        extended.append(contentsOf: signal)
        let right = signal[signal.count - 1]
        for index in 1...n {
            extended.append(2 * right - signal[signal.count - 1 - index])
        }
        return extended
    }

    /// Transposed direct-form II steady state for a unit step, as `scipy.signal.lfilter_zi`.
    private static func stepState(b: [Double], a: [Double]) -> [Double] {
        let gain = b.reduce(0, +) / a.reduce(0, +)
        let difference = zip(b, a).map { $0 - gain * $1 }
        return [difference[1] + difference[2], difference[2]]
    }

    /// One forward pass. `state` is the two delays, scaled by the first sample.
    private static func filter(b: [Double], a: [Double], _ signal: [Double], state: [Double]) -> [Double] {
        var delay = state
        var output = [Double](repeating: 0, count: signal.count)
        for index in signal.indices {
            let sample = signal[index]
            let value = b[0] * sample + delay[0]
            output[index] = value
            delay[0] = b[1] * sample + delay[1] - a[1] * value
            delay[1] = b[2] * sample - a[2] * value
        }
        return output
    }
}
