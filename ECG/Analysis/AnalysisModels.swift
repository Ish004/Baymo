import Foundation

/// A reference is user-selected, not a medical declaration that this ECG is normal.
/// The signal is copied into the version; deleting its source recording never changes it.
nonisolated struct PatientBaselineVersion: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let patientID: UUID
    let version: Int
    let createdAt: Date
    let title: String
    let sourceRecordingID: UUID?
    let sourceDescription: String
    let recording: ECGRecording

    var origin: RecordingOrigin { recording.origin ?? .unknown }
}

nonisolated enum AnalysisState: String, Codable, Sendable {
    case queued, running, needsBaseline, modelUnavailable, failed, completed, cancelled, interrupted
    var isActive: Bool { self == .queued || self == .running }
    var title: String {
        switch self {
        case .queued: "Queued"
        case .running: "Analysing"
        case .needsBaseline: "Baseline needed"
        case .modelUnavailable: "Model not connected"
        case .failed: "Analysis could not finish"
        case .completed: "Analysis completed"
        case .cancelled: "Analysis cancelled"
        case .interrupted: "Analysis interrupted"
        }
    }
}

nonisolated struct AnalysisEngineVersion: Codable, Equatable, Sendable {
    let model: String
    let preprocessing: String
}

/// No conversion into RecordingStatus / urgency. Clinical action policy is a separate future feature.
nonisolated struct ECGAnalysisOutput: Codable, Equatable, Sendable {
    enum Comparison: String, Codable, Sendable {
        case noSignificantChange, changeDetected, inconclusive, notAssessable
        var title: String {
            switch self {
            case .noSignificantChange: "No significant change from baseline"
            case .changeDetected: "Change from baseline detected"
            case .inconclusive: "Comparison is inconclusive"
            case .notAssessable: "Recording could not be assessed"
            }
        }
    }
    let comparison: Comparison
}

nonisolated struct ECGAnalysisAttempt: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    let patientID: UUID
    let recordingID: UUID
    let signalID: UUID?
    let requestedAt: Date
    /// Snapshot pinned when requested. A later selection must not alter a running or finished analysis.
    let baselineID: UUID?
    let baselineVersion: Int?
    let engineVersion: AnalysisEngineVersion?
    var startedAt: Date?
    var finishedAt: Date?
    var state: AnalysisState = .queued
    var failureCode: String?
    var detail: String?
    var output: ECGAnalysisOutput?
}

nonisolated struct ECGAnalysisInput: Sendable {
    let patientID: UUID
    let recordingID: UUID
    let recording: ECGRecording
    let baseline: PatientBaselineVersion
}

/// Future Core ML adapters implement this throwing interface. No model or substitute is bundled.
/// A runner keeps its model/preprocessing revision fixed for its lifetime.
/// The coordinator calls it off the main actor and forwards cancellation.
nonisolated protocol SavedECGAnalyzing: Sendable {
    var version: AnalysisEngineVersion { get }
    func analyze(_ input: ECGAnalysisInput) async throws -> ECGAnalysisOutput
}

nonisolated enum AnalysisWorkflowError: LocalizedError {
    case storageUnavailable, recordingMissing, invalidSignal, wrongPatient, baselineMissing
    var errorDescription: String? {
        switch self {
        case .storageUnavailable: "Save the data successfully before requesting analysis. Use Retry saving and try again."
        case .recordingMissing: "The original ECG is unavailable. Import or record it again."
        case .invalidSignal: "The ECG has missing, nonfinite or inconsistent signal data. Choose another recording."
        case .wrongPatient: "This data belongs to a different patient profile."
        case .baselineMissing: "This baseline version is unavailable. Select another reference ECG."
        }
    }
}

/// Structural integrity only. Quality eligibility and clinical thresholds belong to the agreed model contract.
nonisolated enum ECGSignalIntegrity {
    static func validate(_ signal: ECGRecording) throws {
        guard !signal.channels.isEmpty,
              Set(signal.channels.map(\.lead)).count == signal.channels.count,
              signal.startDate.timeIntervalSince1970.isFinite,
              signal.duration.isFinite, signal.duration > 0, signal.duration < Double(Int.max),
              signal.channels.allSatisfy({ $0.waveform.sampleRate.isFinite && $0.waveform.sampleRate > 0
                  && !$0.waveform.samples.isEmpty && $0.waveform.samples.allSatisfy(\.isFinite) }) else {
            throw AnalysisWorkflowError.invalidSignal
        }
    }
}
