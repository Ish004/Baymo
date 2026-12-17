import SwiftUI

/// Row states for the live check, from the latest status. A row waits until the one above passes.
/// Once the stream has ended (or timed out), anything still open has failed.
nonisolated enum LiveCheck {
    /// Connection, then a heartbeat and electrode contact only when the vest reports them.
    static func layers(reportsHeartbeat: Bool, reportsElectrodeContact: Bool) -> [SignalLayer] {
        var layers: [SignalLayer] = [.received]
        if reportsHeartbeat { layers.append(.looksLikeECG) }
        if reportsElectrodeContact { layers.append(.electrodes) }
        return layers
    }

    static func states(status: DeviceStatus?, finished: Bool, layers: [SignalLayer]) -> [SignalLayer: CheckRowState] {
        var states: [SignalLayer: CheckRowState] = [:]
        var previousPassed = true
        for layer in layers {
            let state = previousPassed ? state(of: layer, status: status, finished: finished) : .waiting
            states[layer] = state
            previousPassed = state == .passed
        }
        return states
    }

    private static func state(of layer: SignalLayer, status: DeviceStatus?, finished: Bool) -> CheckRowState {
        let open: CheckRowState = finished ? .failed : .checking
        guard let status else { return open }
        switch layer {
        case .received:
            return status.isConnected ? .passed : open
        case .looksLikeECG:
            switch status.heartbeatDetected {
            case .some(true): return .passed
            case .some(false): return .failed
            case .none: return open
            }
        case .electrodes:
            guard let contact = status.electrodeContact else { return open }
            if contact.values.contains(false) { return .failed }
            return contact.count == Electrode.allCases.count ? .passed : open
        }
    }
}

/// The live check before recording, for devices that report their status:
/// connected, a heartbeat, and every electrode on the skin.
struct LiveCheckView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow

    @State private var status: DeviceStatus?
    @State private var finished = false
    @State private var run = 0
    /// Why the vest couldn't be prepared, e.g. no file chosen.
    @State private var prepareError: (any Error)?

    private var reporter: (any ECGStatusReporting)? { flow.source as? any ECGStatusReporting }
    private var reportsElectrodeContact: Bool { reporter?.reportsElectrodeContact != false }
    private var layers: [SignalLayer] {
        LiveCheck.layers(reportsHeartbeat: reporter?.reportsHeartbeat != false, reportsElectrodeContact: reportsElectrodeContact)
    }
    private var states: [SignalLayer: CheckRowState] { LiveCheck.states(status: status, finished: finished, layers: layers) }
    private var failedLayer: SignalLayer? { layers.first { states[$0] == .failed } }
    private var allPassed: Bool { layers.allSatisfy { states[$0] == .passed } }

    private var electrodeStates: [Electrode: CheckRowState] {
        (status?.electrodeContact ?? [:]).mapValues { $0 ? .passed : .failed }
    }

    private var looseElectrodes: [Electrode] {
        electrodeStates.filter { $0.value == .failed }.keys.sorted { $0.number < $1.number }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("We check the vest before recording, so the result can be trusted.")
                    .font(.title3)
                SignalCheckRows(device: flow.device, layers: layers, states: states, waitingNote: "Looking for the vest…")
                if reportsElectrodeContact {
                    SensorDiagram(states: electrodeStates, childName: store.child.firstName)
                        .frame(maxWidth: .infinity)
                        .card()
                }
                if let failedLayer {
                    SignalProblemCard(problem: failedLayer
                        .problem(for: flow.device, childName: store.child.firstName, electrodes: looseElectrodes)
                        .explaining(failedLayer == .received ? prepareError : nil))
                } else if allPassed {
                    Label("All green. Keep \(store.child.firstName) still while recording.", systemImage: "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                        .card()
                }
            }
            .padding()
        }
        .screenBackground()
        .actionBar {
            if failedLayer != nil {
                CheckAgainButton(title: "I've fixed it", action: checkAgain)
            } else if allPassed {
                Button {
                    flow.advance(from: .liveCheck)
                } label: {
                    Text("Start recording").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .accessibilityIdentifier("signal.start")
            }
        }
        .navigationTitle("Checking the vest")
        .flowToolbar()
        // Runs again whenever the screen reappears, e.g. after the signal was lost while recording.
        .task(id: run) { await followStatus() }
    }

    private func checkAgain() {
        // The parent has fixed it: the scenario has played out.
        store.consumeScenario()
        run += 1
    }

    private func followStatus() async {
        status = nil
        finished = false
        prepareError = nil
        guard let reporter else { return }
        do {
            try await reporter.prepare()
        } catch {
            if Task.isCancelled { return }
            prepareError = error
            finished = true
            return
        }
        let deadline = Task {
            try? await Task.sleep(for: store.liveCheckTimeout)
            if !Task.isCancelled { finished = true }
        }
        defer { deadline.cancel() }
        for await update in reporter.statusUpdates() {
            withAnimation { status = update }
            if failedLayer != nil || allPassed { break }
        }
        if Task.isCancelled { return }
        finished = true
    }
}
