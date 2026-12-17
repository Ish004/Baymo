import SwiftUI

/// Gets the finished recording from the device or file, checks it, then analyses it.
/// Every recording path but the vest session ends here: a file the parent chose, a device that only records,
/// and the hidden Apple Watch.
struct RecordingCheckView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow

    @State private var states: [SignalLayer: CheckRowState] = [:]
    @State private var report: QualityReport?
    @State private var failedLayer: SignalLayer?
    @State private var isReady = false
    @State private var pendingResult: PendingResult?
    @State private var run = 0
    @State private var fetchError: (any Error)?
    @State private var isPickingFile = false

    private var device: RecordingDevice { flow.device }
    private var controlsRecording: Bool { flow.source?.capabilities.controlsRecording ?? false }
    private var choosesFile: Bool { flow.source?.capabilities.choosesFile ?? false }
    private var capturesOnly: Bool { store.analyzer is CaptureOnlyAnalyzer }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                intro
                    .font(.title3)
                if capturesOnly {
                    if failedLayer == nil, !isReady { ProgressView("Reading ECG data…").frame(maxWidth: .infinity).padding() }
                } else {
                    SignalCheckRows(device: device, stage: .recording, states: states, waitingNote: waitingNote)
                }
                if let failedLayer {
                    SignalProblemCard(problem: failedLayer.problem(
                        for: device,
                        stage: .recording,
                        childName: store.child.firstName,
                        electrodes: report?.looseElectrodes ?? [],
                        shortRecording: report?.isTooShort == true ? report?.duration : nil
                    ).explaining(failedLayer == .received ? fetchError : nil)) {
                        if !choosesFile, let report, !report.looseElectrodes.isEmpty {
                            SensorDiagram(states: diagramStates(report), childName: store.child.firstName)
                        }
                    }
                } else if isReady {
                    readyCard
                }
            }
            .padding()
        }
        .screenBackground()
        .actionBar {
            if failedLayer != nil, choosesFile {
                Button(action: chooseAnotherFile) {
                    Text("Choose another file").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .accessibilityIdentifier("check.chooseAnotherFile")
            } else if failedLayer != nil {
                // The vest needs a new recording; the watch may simply not have synced yet.
                CheckAgainButton(title: device == .vest ? "Record again" : "Check again", action: tryAgain)
            } else if isReady {
                Button(action: finish) {
                    Text(capturesOnly ? "Save recording" : "Continue").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .accessibilityIdentifier("check.continue")
            }
        }
        .navigationTitle(capturesOnly ? "Import ECG" : "Checking the ECG")
        .flowToolbar(hidesBackButton: controlsRecording)
        .task(id: run) { await runCheck() }
        .csvFilePicker(isPresented: $isPickingFile, onPick: checkFile)
    }

    @ViewBuilder private var intro: some View {
        if capturesOnly {
            Text(store.analysisEngine == nil
                 ? "Save the original ECG on this phone. Automatic analysis is not connected yet."
                 : "Save the original ECG on this phone. You can compare it with a baseline after saving.")
        } else {
            switch device {
            case .otherDevice: Text("We read the file and check it, so the result can be trusted.")
            case .vest, .appleWatch: Text("We get the recording from the \(device.title) and check it, so the result can be trusted.")
            }
        }
    }

    private func chooseAnotherFile() {
        if let url = store.sampleToPick?.url() {
            checkFile(url)
        } else {
            isPickingFile = true
        }
    }

    private func checkFile(_ url: URL) {
        flow.chooseFile(url)
        run += 1
    }

    private var waitingNote: LocalizedStringKey {
        switch (device, controlsRecording) {
        case (.appleWatch, _): "Waiting for the watch. This can take up to a minute."
        case (.otherDevice, _): "Reading the file…"
        case (.vest, true): "Getting the recording from the vest…"
        case (.vest, false): "Start the recording on the vest. We'll fetch it when it's done."
        }
    }

    private var readyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Recording received", systemImage: "checkmark.seal.fill")
                .font(.headline)
                .foregroundStyle(.green)
            if capturesOnly, let recording = pendingResult?.recording {
                LabeledContent("Duration", value: "\(Int(recording.duration)) sec")
                LabeledContent("Leads", value: recording.channels.map(\.lead.rawValue).joined(separator: ", "))
                if let rate = recording.channels.first?.waveform.sampleRate {
                    LabeledContent("Sample rate", value: "\(rate.formatted()) Hz")
                }
            }
            switch device {
            case .vest: Text("You can take the vest off now.")
            case .appleWatch: Text("You can take the watch off now.")
            case .otherDevice: EmptyView()
            }
        }
        .card()
    }

    private func diagramStates(_ report: QualityReport) -> [Electrode: CheckRowState] {
        Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, report.looseElectrodes.contains($0) ? .failed : .passed) })
    }

    private func tryAgain() {
        store.consumeScenario(for: flow.source?.capabilities)
        if controlsRecording {
            // The app starts recordings on this device: record again.
            flow.path.removeLast()
            flow.path.append(.record)
        } else {
            run += 1
        }
    }

    private func finish() {
        if let pendingResult {
            flow.finish(with: pendingResult, store: store)
        }
    }

    private func runCheck() async {
        failedLayer = nil
        isReady = false
        report = nil
        fetchError = nil
        for layer in SignalLayer.allCases {
            states[layer] = .waiting
        }
        let outcome = await FinishedRecordingCheck.run(flow: flow, store: store) { layer, state in
            states[layer] = state
        }
        switch outcome {
        case nil:
            return
        case .failed(let failure):
            report = failure.report
            fetchError = failure.error
            fail(failure.layer)
        case .passed(let result):
            pendingResult = result
            if controlsRecording {
                // The parent already waited through the countdown: straight to the result.
                // Let the push to this screen settle first: this screen hides its back button, and pushing the result
                // straight away leaves the navigation transition stuck.
                try? await Task.sleep(for: .milliseconds(600))
                if Task.isCancelled { return }
                finish()
            } else {
                withAnimation { isReady = true }
            }
        }
    }

    private func fail(_ layer: SignalLayer) {
        states[layer] = .failed
        withAnimation { failedLayer = layer }
    }
}
