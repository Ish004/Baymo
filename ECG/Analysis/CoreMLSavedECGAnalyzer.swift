import CoreML
import Foundation

/// Runs the v7 method C network on a saved ECG and the baseline selected for that attempt.
///
/// Only the first minute is scored: at most six 10-second windows from the start of the recording.
/// The saved Red, Amber, and Yellow cuts were measured on that minute. Later minutes must not be
/// added to this score. A 5- or 10-minute result needs a new measured rule.
///
/// The model scores one window. This type averages the rhythm probability, then applies the blend
/// from this run: today's probability minus 0.25 times the baseline's. A belt recording is converted
/// to millivolts with the paper's 800 Hz chain before it reaches this type. Hospital recordings are
/// already millivolts, so this type does not add another band-pass.
nonisolated final class CoreMLSavedECGAnalyzer: SavedECGAnalyzing, @unchecked Sendable {
    let version = AnalysisEngineVersion(
        model: "ecg_crnn_I-II-V1_arrhythmia_C_group3",
        preprocessing: "median-clip-250hz-no-bandpass/1"
    )

    private let model: MLModel

    /// Loads the compiled model once. The caller keeps this instance for the life of the engine.
    init(bundle: Bundle = .main) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        guard let url = bundle.url(forResource: "ECGCRNN", withExtension: "mlmodelc") else {
            throw AnalyzerError.modelMissing
        }
        model = try MLModel(contentsOf: url, configuration: configuration)
    }

    func analyze(_ input: ECGAnalysisInput) async throws -> ECGAnalysisOutput {
        guard let recording = BeltMillivolts.forAnalysis(input.recording),
              let baselineRecording = BeltMillivolts.forAnalysis(input.baseline.recording) else {
            return ECGAnalysisOutput(comparison: .notAssessable)
        }
        guard let today = try rhythmProbability(of: recording) else {
            return ECGAnalysisOutput(comparison: .notAssessable)
        }
        try Task.checkCancellation()
        guard let baseline = try rhythmProbability(of: baselineRecording) else {
            return ECGAnalysisOutput(comparison: .notAssessable)
        }
        let score = today - Rule.blend * baseline
        return ECGAnalysisOutput(comparison: Rule.comparison(for: score))
    }

    /// Mean rhythm probability of the first minute only, or nil when I, II, and V1 cannot fill one window.
    private func rhythmProbability(of recording: ECGRecording) throws -> Float? {
        guard let leads = preparedLeads(of: recording) else { return nil }
        let windowCount = min(leads[0].count / Rule.windowSamples, Rule.maxWindows)
        guard windowCount > 0 else { return nil }
        var total: Float = 0
        for index in 0..<windowCount {
            try Task.checkCancellation()
            let start = index * Rule.windowSamples
            let end = start + Rule.windowSamples
            let window = (0..<3).map { scaled(Array(leads[$0][start..<end])) }
            total += sigmoid(try logits(forPreparedWindow: window)[0])
        }
        return total / Float(windowCount)
    }

    private func preparedLeads(of recording: ECGRecording) -> [[Float]]? {
        let leads = Rule.leads.compactMap { lead -> [Float]? in
            guard let waveform = recording.channel(lead)?.waveform else { return nil }
            return samples(at: Rule.sampleRate, from: waveform)
        }
        guard leads.count == Rule.leads.count else { return nil }
        let count = leads.map(\.count).min() ?? 0
        guard count >= Rule.windowSamples else { return nil }
        return leads.map { Array($0.prefix(count)) }
    }

    private func samples(at targetRate: Double, from waveform: Waveform) -> [Float]? {
        let source = waveform.samples
        guard waveform.sampleRate > 0, !source.isEmpty, source.allSatisfy(\.isFinite) else { return nil }
        if abs(waveform.sampleRate - targetRate) < 0.01 { return source }
        let count = Int((Double(source.count) / waveform.sampleRate * targetRate).rounded(.down))
        guard count > 1, source.count > 1 else { return nil }
        let scale = waveform.sampleRate / targetRate
        return (0..<count).map { index in
            let position = Double(index) * scale
            let left = min(Int(position), source.count - 1)
            let right = min(left + 1, source.count - 1)
            let fraction = Float(position - Double(left))
            return source[left] * (1 - fraction) + source[right] * fraction
        }
    }

    /// The notebook subtracts each lead's median, then keeps samples inside −5...5.
    private func scaled(_ samples: [Float]) -> [Float] {
        let middle = median(samples)
        return samples.map { min(5, max(-5, $0 - middle)) }
    }

    private func median(_ samples: [Float]) -> Float {
        let ordered = samples.sorted()
        let middle = ordered.count / 2
        if ordered.count.isMultiple(of: 2) {
            return (ordered[middle - 1] + ordered[middle]) / 2
        }
        return ordered[middle]
    }

    /// The six logits for one prepared window, in the notebook's output order. Rhythm is the first.
    func logits(forPreparedWindow leads: [[Float]]) throws -> [Float] {
        let array = try MLMultiArray(shape: [1, 3, NSNumber(value: Rule.windowSamples)], dataType: .float32)
        let values = array.dataPointer.bindMemory(to: Float.self, capacity: 3 * Rule.windowSamples)
        let leadStride = array.strides[1].intValue
        let sampleStride = array.strides[2].intValue
        for lead in 0..<3 {
            for sample in 0..<Rule.windowSamples {
                values[lead * leadStride + sample * sampleStride] = leads[lead][sample]
            }
        }
        let input = try MLDictionaryFeatureProvider(dictionary: ["window": MLFeatureValue(multiArray: array)])
        let output = try model.prediction(from: input)
        guard let logits = output.featureValue(for: "logits")?.multiArrayValue else {
            throw AnalyzerError.outputMissing
        }
        return (0..<6).map { value(logits, lastIndex: $0) }
    }

    private func value(_ array: MLMultiArray, lastIndex: Int) -> Float {
        var index = Array(repeating: NSNumber(value: 0), count: array.shape.count)
        index[index.count - 1] = NSNumber(value: lastIndex)
        return array[index].floatValue
    }

    private func sigmoid(_ value: Float) -> Float {
        1 / (1 + exp(-value))
    }
}

private enum Rule {
    static let sampleRate = 250.0
    static let windowSamples = 2500
    /// First minute only. Six windows from the start. Do not raise this without a new measured rule.
    static let maxWindows = 6
    static let leads: [ECGLead] = [.i, .ii, .v1]
    /// From this run's saved app rule: score = today − 0.25 × baseline.
    static let blend: Float = 0.25
    static let red: Float = 0.3020521104335785
    static let amber: Float = 0.10214278101921082
    static let yellow: Float = 0.05299062281847

    static func comparison(for score: Float) -> ECGAnalysisOutput.Comparison {
        if score >= red { return .changeDetected }
        if score >= amber { return .changeDetected }
        if score >= yellow { return .inconclusive }
        return .noSignificantChange
    }
}

private enum AnalyzerError: Error {
    case modelMissing
    case outputMissing
}
