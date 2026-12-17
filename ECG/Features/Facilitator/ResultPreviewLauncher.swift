import SwiftUI

/// Builds a simulated vest recording, analyses it, saves it, and points a recording flow at the result.
/// Shared by the facilitator panel and the `-previewResult` launch argument.
@MainActor
enum ResultPreview {
    /// The recording is never shorter than `SimulatedVestSource.shortestRecording`.
    /// Returns false when the scenario produces no signal.
    @discardableResult
    static func openResult(
        in store: DemoStore,
        scenario: DemoScenario,
        looseElectrode: Electrode,
        seconds: Double,
        flow: RecordingFlow,
        statusOverride: RecordingStatus? = nil
    ) async -> Bool {
        let seconds = max(seconds, SimulatedVestSource.shortestRecording)
        let baseline = store.baseline
        let restingHeartRate = Double(baseline.heartRate > 0 ? baseline.heartRate : DemoData.restingHeartRate)
        let made = await Task.detached(priority: .userInitiated) { () -> (ECGRecording, QualityReport)? in
            guard let recording = SimulatedVestSource.recording(
                for: scenario, looseElectrode: looseElectrode, restingHeartRate: restingHeartRate, seconds: seconds, endingAt: .now
            ) else { return nil }
            return (recording, RecordingQualityCheck.evaluate(recording))
        }.value
        guard let (recording, quality) = made else { return false }
        let analysis = await store.analyzer.analyze(recording, quality: quality, baseline: baseline)
        let result = PendingResult(recording: recording, analysis: analysis, analyzerVersion: store.analyzer.version)
        var entry = result.entry(date: .now, notes: "", symptoms: [])
        if let statusOverride {
            entry.status = statusOverride
            entry.origin = .simulated
        }
        store.save(entry, recording: recording)
        flow.savedEntryID = entry.id
        flow.path = [.result]
        return true
    }
}

#if DEBUG
/// Facilitator and demo aid, debug builds only. `-previewResult <scenario>` (for example `normal`,
/// `changeInPart`, `abnormal`) opens the result screen for a simulated vest recording of that scenario,
/// analysed against the current baseline and saved like a real one. `-previewResultSeconds 60` sets its
/// length (30 s by default, what the demo's 20-second countdown records).
struct ResultPreviewLauncher: ViewModifier {
    @Environment(DemoStore.self) private var store
    @State private var flow = RecordingFlow()
    @State private var isPresented = false
    @State private var hasRun = false

    func body(content: Content) -> some View {
        content
            .task {
                guard !hasRun else { return }
                hasRun = true
                await openPreview()
            }
            .fullScreenCover(isPresented: $isPresented) {
                RecordingFlowView(flow: flow)
            }
    }

    private func openPreview() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-previewResult"),
              arguments.indices.contains(index + 1),
              let scenario = DemoScenario(rawValue: arguments[index + 1]) else { return }
        var seconds = SimulatedVestSource.shortestRecording
        if let index = arguments.firstIndex(of: "-previewResultSeconds"),
           arguments.indices.contains(index + 1),
           let value = Double(arguments[index + 1]) {
            seconds = max(value, SimulatedVestSource.shortestRecording)
        }
        // Isolated UI fixture for legacy outcome layouts; never enabled by the product flow.
        var statusOverride: RecordingStatus?
        if store.isUITesting, let index = arguments.firstIndex(of: "-previewStatus"),
           arguments.indices.contains(index + 1), let status = RecordingStatus(rawValue: arguments[index + 1]) {
            statusOverride = status
        }
        let opened = await ResultPreview.openResult(
            in: store,
            scenario: scenario,
            looseElectrode: .la,
            seconds: seconds,
            flow: flow,
            statusOverride: statusOverride
        )
        guard opened else { return }
        flow.close = { isPresented = false }
        isPresented = true
    }
}

extension View {
    func resultPreviewOnLaunch() -> some View {
        modifier(ResultPreviewLauncher())
    }
}
#endif
