import Foundation

/// Gets the finished recording from the source, checks it, then analyses it.
/// Shared by the check screen (files, the watch, a vest that only records) and the vest session.
enum FinishedRecordingCheck {
    enum Outcome {
        case passed(PendingResult)
        case failed(Failure)
    }

    /// Why the recording can't be used.
    struct Failure {
        let layer: SignalLayer
        /// The quality check, when the recording arrived.
        var report: QualityReport?
        /// Why the recording couldn't be fetched, when the source said.
        var error: (any Error)?
    }

    /// `progress` reports each check layer as it runs. Nil when the task was cancelled.
    static func run(
        flow: RecordingFlow,
        store: DemoStore,
        progress: (SignalLayer, CheckRowState) -> Void = { _, _ in }
    ) async -> Outcome? {
        guard let source = flow.source else { return nil }
        progress(.received, .checking)
        let recording: ECGRecording?
        var fetchError: (any Error)?
        do {
            try await source.prepare()
            recording = try await source.nextRecording(after: flow.searchStart, timeout: store.fetchTimeout)
        } catch {
            if Task.isCancelled { return nil }
            fetchError = error
            recording = nil
        }
        if Task.isCancelled { return nil }
        guard var recording else {
            return .failed(Failure(layer: .received, error: fetchError))
        }
        if source is SimulatedVestSource || source is SimulatedWatchSource || source is ExternalVestSource || source is BluetoothVestSource {
            // The physical belt already marks its own recording. VestSim stays a test recording.
            if recording.origin != .device { recording.origin = .simulated }
        } else if source is ChosenFileECGSource || source is FileECGSource {
            // A reimported test file must never become a real measurement.
            if recording.origin != .simulated { recording.origin = .imported }
        } else {
            recording.origin = .device
        }
        progress(.received, .passed)

        if store.analyzer is CaptureOnlyAnalyzer {
            // Capture validates data integrity, not rhythm regularity or clinical suitability.
            do { try ECGSignalIntegrity.validate(recording) }
            catch { return .failed(Failure(layer: .received, error: error)) }
            let analysis = AnalysisResult(status: .notAnalyzed, heartRate: 0, reasons: [])
            return .passed(PendingResult(recording: recording, analysis: analysis, analyzerVersion: store.analyzer.version))
        }

        let quality = await Task.detached(priority: .userInitiated) { RecordingQualityCheck.evaluate(recording) }.value
        for layer in [SignalLayer.looksLikeECG, .electrodes] {
            progress(layer, .checking)
            try? await Task.sleep(for: store.stepDelay)
            if Task.isCancelled { return nil }
            if quality.failedLayer == layer {
                // Only a newer recording counts for the next try.
                flow.searchStart = recording.endDate
                return .failed(Failure(layer: layer, report: quality))
            }
            progress(layer, .passed)
        }

        let analyzer = store.analyzer
        let analysis = await analyzer.analyze(recording, quality: quality, baseline: store.baseline)
        if Task.isCancelled { return nil }
        store.consumeScenario(for: source.capabilities)
        return .passed(PendingResult(recording: recording, analysis: analysis, analyzerVersion: analyzer.version))
    }
}
