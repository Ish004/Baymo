import SwiftUI

/// The blocks under the session's timer card.
nonisolated enum SessionBlock: CaseIterable {
    case sensors
    case vest
    case heartbeat
    case movement
}

nonisolated enum SessionBlockState: Equatable {
    case waiting
    case checking
    case working
    /// Highlighted, with its fix.
    case needsFixing
}

/// Which state each block shows. At most one block needs fixing at a time; the blocks that depend on it wait.
nonisolated enum SessionBlocks {
    static func states(
        stage: SessionModel.Stage,
        check: [SignalLayer: CheckRowState],
        failedResultLayer: SignalLayer?,
        moving: Bool = false
    ) -> [SessionBlock: SessionBlockState] {
        switch stage {
        case .checking, .ready:
            // The live check runs connected → heartbeat → electrodes; movement shows once the vest is connected.
            return [
                .vest: state(check[.received]),
                .heartbeat: state(check[.looksLikeECG]),
                .sensors: state(check[.electrodes]),
                .movement: check[.received] == .passed ? .working : .waiting,
            ]
        case .recording:
            // The child moving is a warning only: the recording carries on.
            var states = all(.working)
            if moving { states[.movement] = .needsFixing }
            return states
        case .checkingResult:
            return all(.working)
        case .signalLost(.sensors):
            return [.sensors: .needsFixing, .heartbeat: .waiting, .vest: .working, .movement: .working]
        case .signalLost(.connection):
            return [.vest: .needsFixing, .sensors: .waiting, .heartbeat: .waiting, .movement: .waiting]
        case .failed:
            var states = all(.working)
            if let failedResultLayer {
                states[block(for: failedResultLayer)] = .needsFixing
            }
            return states
        }
    }

    static func block(for layer: SignalLayer) -> SessionBlock {
        switch layer {
        case .received: .vest
        case .looksLikeECG: .heartbeat
        case .electrodes: .sensors
        }
    }

    private static func all(_ state: SessionBlockState) -> [SessionBlock: SessionBlockState] {
        Dictionary(uniqueKeysWithValues: SessionBlock.allCases.map { ($0, state) })
    }

    private static func state(_ row: CheckRowState?) -> SessionBlockState {
        switch row {
        case .passed: .working
        case .failed: .needsFixing
        case .checking: .checking
        case .waiting, nil: .waiting
        }
    }
}

/// The vest's one screen: the just-in-time check, the recording, which starts again if the signal is lost, and checking the result. For sources that report their status and start recordings.
struct SessionView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow

    /// What the screen's task runs. A new value cancels the old run and starts the new one.
    private enum Run: Hashable {
        case check(attempt: Int)
        case record(attempt: Int)
    }

    @State private var model: SessionModel
    @State private var run = Run.check(attempt: 0)
    @State private var attempts = 0
    /// The vest's latest status.
    @State private var status: DeviceStatus?
    /// The live check stopped waiting: anything still open has failed.
    @State private var checkFinished = false
    /// Why the vest couldn't be prepared, or the recording couldn't start.
    @State private var startError: (any Error)?
    /// Why the finished recording can't be used.
    @State private var resultFailure: FinishedRecordingCheck.Failure?
    @State private var showSimulator = false
    /// The live vest log, shown over the countdown only while the facilitator switch is on.
    @State private var showsVestDebug = false
    /// When the warning now on screen appeared.
    @State private var alertSince: Date?
    /// When Baymo left the screen, while it's away.
    @State private var leftScreenAt: Date?
    /// The warning already scheduled as a notification while Baymo is away.
    @State private var notifiedAlert: SessionAlert?
    @State private var liveActivity = CheckLiveActivity()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    init(total: Int) {
        _model = State(initialValue: SessionModel(total: total))
    }

    private var childName: String { store.child.firstName }
    private var reporter: (any ECGStatusReporting)? { flow.source as? any ECGStatusReporting }
    private var usesBluetoothConnectionSheet: Bool {
        #if DEBUG
        if store.isUITesting && ProcessInfo.processInfo.arguments.contains("-testConnectionSheet") { return true }
        #endif
        return flow.source is BluetoothVestSource
    }
    private var isExternalVest: Bool { flow.source is ExternalVestSource || flow.source is BluetoothVestSource }
    private var externalSessionFailure: String? {
        if let source = flow.source as? ExternalVestSource { return source.sessionFailure }
        if let source = flow.source as? BluetoothVestSource { return source.sessionFailure }
        return nil
    }
    private var externalSessionFailed: Bool { externalSessionFailure != nil }
    private var externalLiveDuration: Int? {
        if let source = flow.source as? ExternalVestSource { return source.liveDuration }
        if let source = flow.source as? BluetoothVestSource { return source.liveDuration }
        return nil
    }
    private var externalRecordingFinished: Bool {
        if let source = flow.source as? ExternalVestSource { return source.recordingFinished }
        if let source = flow.source as? BluetoothVestSource { return source.recordingFinished }
        return false
    }
    private var timeLeft: Int { max(0, model.total - model.elapsed) }
    private var reportsElectrodeContact: Bool { reporter?.reportsElectrodeContact != false }
    private var layers: [SignalLayer] {
        LiveCheck.layers(reportsHeartbeat: reporter?.reportsHeartbeat != false, reportsElectrodeContact: reportsElectrodeContact)
    }
    private var checkStates: [SignalLayer: CheckRowState] {
        LiveCheck.states(status: status, finished: checkFinished, layers: layers)
    }
    private var checkFailedLayer: SignalLayer? { layers.first { checkStates[$0] == .failed } }
    private var checkPassed: Bool { layers.allSatisfy { checkStates[$0] == .passed } }
    private var blocks: [SessionBlock: SessionBlockState] {
        SessionBlocks.states(stage: model.stage, check: checkStates, failedResultLayer: resultFailure?.layer, moving: model.isMoving)
    }
    private var isSignalLost: Bool {
        if case .signalLost = model.stage { return true }
        return false
    }
    private var currentAlert: SessionAlert? { SessionAlert.current(stage: model.stage, isMoving: model.isMoving) }
    /// What to tell the parent while Baymo is away, and since when. Leaving Baymo stops a Wi-Fi vest recording.
    private var offScreenAlert: (alert: SessionAlert, since: Date)? {
        guard let leftScreenAt else { return nil }
        if flow.source is ExternalVestSource, model.stage == .recording || isSignalLost { return (.recordingStopped, leftScreenAt) }
        guard let currentAlert else { return nil }
        return (currentAlert, alertSince ?? leftScreenAt)
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                Group {
                    switch model.stage {
                    case .checking, .ready: preparation
                    case .recording: recording(minHeight: geometry.size.height - 32)
                    case .checkingResult: saving
                    case .signalLost, .failed: interrupted
                    }
                }
                .padding(.horizontal, 22).padding(.top, isPreparing ? 22 : 16).padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background {
            BaymoClinicalBackground(neutral: isSignalLost || model.stage == .failed || checkFailedLayer != nil,
                                    attention: model.stage == .recording && model.isMoving,
                                    showsWave: model.stage != .recording,
                                    interrupted: isSignalLost || model.stage == .failed)
            if model.stage == .recording {
                RecordingWater(progress: min(1, Double(model.elapsed) / Double(max(1, model.total))), attention: model.isMoving)
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if isPreparing || isSignalLost || model.stage == .failed {
                VStack(spacing: 10) { actions }
                    .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 12)
            }
        }
        .sheet(isPresented: $showSimulator, onDismiss: { checkAgain() }) {
            NavigationStack {
                Group {
                    if usesBluetoothConnectionSheet {
                        // The presenting session owns this sheet. Keep its dismissal out of
                        // the nested connection view's environment/navigation stack.
                        BluetoothConnectionView(onContinue: { showSimulator = false }, onSkip: { showSimulator = false })
                    } else {
                        SimulatorConnectionView()
                    }
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) {
                    Button("Back", systemImage: "chevron.left") { showSimulator = false }
                        .accessibilityIdentifier("session.settingsBack")
                } }
            }
        }
        .onAppear {
            if isExternalVest { UIApplication.shared.isIdleTimerDisabled = true }
            #if DEBUG
            if store.isUITesting && ProcessInfo.processInfo.arguments.contains("-testConnectionSheet") {
                store.bluetoothVest.showUITestState("connected")
                showSimulator = true
            }
            #endif
        }
        .onDisappear {
            if isExternalVest { UIApplication.shared.isIdleTimerDisabled = false }
            if notifiedAlert != nil { SessionAlertNotifier.cancel() }
            liveActivity.end()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                leftScreenAt = nil
            case .background:
                leftScreenAt = .now
                // Bluetooth keeps running in the background; the Wi-Fi link can't.
                if flow.source is ExternalVestSource { store.externalVest.interruptForBackground() }
            case .inactive: return
            @unknown default: return
            }
            updateAlertNotification()
        }
        .onChange(of: currentAlert) { _, alert in
            alertSince = alert == nil ? nil : .now
            updateAlertNotification()
        }
        .onChange(of: model.stage) { _, stage in
            if stage != .recording { showsVestDebug = false }
            updateLiveActivity()
        }
        .sheet(isPresented: $showsVestDebug) {
            NavigationStack {
                VestDebugView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsVestDebug = false }
                                .accessibilityIdentifier("session.vestDebug.done")
                        }
                    }
            }
        }
        .onChange(of: model.isMoving) { updateLiveActivity() }
        .onChange(of: model.total) { updateLiveActivity() }
        .navigationTitle(model.stage == .checking || model.stage == .ready ? "Get Ready" : "")
        .navigationBarTitleDisplayMode(.inline)
        .flowToolbar(model.stage == .recording ? .stopRecording : .none, hidesBackButton: true)
        .toolbar(isPreparing || model.stage == .recording ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if isPreparing {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back", systemImage: "chevron.left") { flow.close() }
                        .accessibilityIdentifier("flow.cancel")
                }
            }
            // Developer launches only. The one-phone demo picks its problems in the hidden facilitator panel.
            if store.allowsDemoControls, flow.source is SimulatedVestSource, model.stage == .recording || isSignalLost {
                ToolbarItem(placement: .topBarTrailing) {
                    if let source = flow.source as? SimulatedVestSource {
                        DemoRecordingControls(source: source, looseElectrode: store.looseElectrode)
                            .equatable()
                            .transaction { $0.animation = nil }
                    }
                }
            }
        }
        .task(id: run) {
            #if DEBUG
            if applyDesignPreview() { return }
            #endif
            switch run {
            case .check: await runCheck()
            case .record: await record()
            }
        }
    }

    #if DEBUG
    /// Deterministic UI-test snapshots of live states; never enabled in a normal launch.
    private func applyDesignPreview() -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        guard store.isUITesting, let index = arguments.firstIndex(of: "-sessionPreview"),
              arguments.indices.contains(index + 1) else { return false }
        let preview = arguments[index + 1]
        var update = DeviceStatus(isConnected: true,
                                  electrodeContact: Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, true) }),
                                  heartbeatDetected: true, isRecording: true)
        var fixture = SessionModel(total: 600)
        checkFinished = true
        if preview == "preparationDisconnected" { update.isConnected = false }
        if preview == "preparationElectrodes" || preview == "signalLost" {
            update.electrodeContact?[.ra] = false
            update.electrodeContact?[.rl] = false
        }
        if !preview.hasPrefix("preparation") {
            fixture.checkPassed()
            fixture.start()
            let elapsed = ["recordingStart": 0, "recordingMiddle": 150, "recordingEnd": 570,
                           "recordingAlmostDone": 599, "moving": 450, "saving": 600][preview] ?? 150
            for _ in 0..<elapsed { fixture.tick() }
            if preview == "disconnected" { update.isConnected = false }
            update.movementDetected = preview == "moving"
            fixture.receive(update)
        } else if preview == "preparationReady" {
            fixture.checkPassed()
        }
        status = update
        model = fixture
        return true
    }
    #endif

    // MARK: - Presentation

    private var isPreparing: Bool { model.stage == .checking || model.stage == .ready }

    private var preparation: some View {
        VStack(alignment: .leading, spacing: 16) {
            if checkFailedLayer == .received {
                deviceStatus.background(Color.baymoBackground, in: .capsule)
                disconnectedCard
            } else if checkFailedLayer == nil {
                VStack(spacing: 0) {
                    deviceStatus
                    electrodesCard
                }
                .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                .compositingGroup()
                .shadow(color: .black.opacity(0.05), radius: 10, y: 4)
            } else {
                deviceStatus.background(Color.baymoBackground, in: .capsule)
                electrodesCard
            }
        }
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
    }

    private var deviceStatus: some View {
        HStack(spacing: 10) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.title3)
            Text("ECG Vest").font(.body)
            Spacer(minLength: 8)
            Text(status?.isConnected == true ? "Connected" : checkFinished ? "Not connected" : "Checking…")
                .font(.footnote).foregroundStyle(status?.isConnected == true ? Color.accentColor : checkFinished ? .baymoEmergency : .secondary)
                .padding(.horizontal, 14).padding(.vertical, 3)
                .background(status?.isConnected == true ? Color.baymoSurface : Color.baymoDisconnectedSurface, in: .capsule)
            if status?.isConnected == true, let battery = status?.batteryPercent {
                vestBattery(battery)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .accessibilityIdentifier("session.vest")
    }

    private func vestBattery(_ percent: Int) -> some View {
        let low = percent <= 20
        return Label("\(percent)%", systemImage: "battery.100")
            .font(.footnote)
            .foregroundStyle(low ? Color.baymoAttention : .secondary)
            .accessibilityLabel("Vest battery \(percent) percent")
            .accessibilityIdentifier("session.vestBattery")
    }

    private var electrodesCard: some View {
        let needsFix = checkFailedLayer != nil || isSignalLost
        let touching = diagramStates.values.filter { $0 == .passed }.count
        return VStack(alignment: .leading, spacing: 0) {
            if needsFix {
                Color.baymoAttention.frame(height: 14).accessibilityLabel("Action required")
            }
            VStack(alignment: .leading, spacing: 16) {
                Text("Electrodes").font(.headline).frame(maxWidth: .infinity)
                SensorDiagram(states: diagramStates, childName: childName, height: 174, usesVestLocations: true)
                    .frame(maxWidth: .infinity)
                Label(touching == 0 && !checkFinished && !needsFix ? "Checking…" : needsFix ? "\(5 - touching) of 5 aren’t connected" : "\(touching) of 5 in place", systemImage: needsFix ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: touching)
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(needsFix ? Color.baymoAttention.opacity(0.16) : .baymoSurface, in: .capsule)
                    .frame(maxWidth: .infinity)
                if needsFix {
                    if checkFailedLayer == .electrodes || isSignalLost {
                        Text("\(5 - touching) \(5 - touching == 1 ? "Electrode isn’t" : "Electrodes aren’t") sending data")
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    } else if let problem = signalProblem {
                        Text(problem.reason).font(.headline)
                        Text(problem.fix).font(.subheadline).foregroundStyle(.secondary)
                    }
                    BaymoSteps(steps: ["Check all the electrodes are touching the skin", "Make sure the skin is dry and the electrodes lie flat against it.", "Press the electrodes down gently for a few seconds."], color: .baymoAttention, compact: true, textFont: .subheadline)
                }
            }.padding(.horizontal, needsFix ? 14 : 24).padding(.top, 16).padding(.bottom, 24)
        }
        .background(needsFix ? Color.baymoWarningSurface : .baymoBackground, in: .rect(cornerRadius: 24))
        .clipShape(.rect(cornerRadius: 24))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("session.sensors")
        // A light tap as each electrode touches, and a success tap when all five are in place.
        .sensoryFeedback(trigger: touching) { old, new in
            new > old ? (new == 5 ? .success : .impact(weight: .light)) : nil
        }
        .onTapGesture(count: 2) { simulate(.sensorOff(store.looseElectrode), in: .sensors) }
    }

    private var disconnectedCard: some View {
        VStack(spacing: 0) {
            Color.baymoEmergency.frame(height: 14)
            VStack(alignment: .leading, spacing: 14) {
                VestConnectionIllustration(connected: false, showsConnectionLoss: true)
                    .frame(height: 135).padding(.top, 6).padding(.bottom, 26)
                Text("The vest is not connected").font(.headline)
                BaymoSteps(steps: connectionSteps, color: .gray, compact: true, textFont: .callout)
                if isExternalVest {
                    Button { showSimulator = true } label: {
                        HStack { Text("Open Settings"); Spacer(); Image(systemName: "chevron.right") }
                            .font(.subheadline.weight(.semibold)).padding(14)
                            .background(Color.baymoBackground, in: .capsule)
                    }.buttonStyle(.plain).padding(.top, 8)
                        .accessibilityIdentifier("session.connectionSettings")
                    Text("Check vest & phone connection in Settings.")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16)
                }
            }.padding(20)
        }
        .background(Color.baymoDisconnectedSurface, in: .rect(cornerRadius: 24))
        .clipShape(.rect(cornerRadius: 24))
    }

    private var connectionSteps: [String] {
        // The same steps for every link, in vest words: the parent never sees how the demo vest connects.
        if flow.source is ExternalVestSource {
            return ["Make sure the vest is turned on.", "Keep the vest close to your phone.", "Make sure your phone is on the same Wi-Fi as the vest."]
        }
        return ["Make sure Bluetooth is turned on.", "Keep the vest close to your phone.", "Make sure the vest is turned on."]
    }

    private func recording(minHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Label { RecordingDots() } icon: { Image(systemName: "waveform.path.ecg") }
                .font(.title.bold())
            Spacer(minLength: 32)
                .frame(height: textSize.isAccessibilitySize ? 32 : max(32, minHeight * 0.32 - 34))
            VStack(spacing: 8) {
                Text(timeLeft <= 10 ? "Almost done" : "Time left").font(.title3.weight(.semibold))
                Text(minutesSeconds(timeLeft))
                    .font(.system(size: 100, weight: .bold, design: .default))
                    .monospacedDigit().contentTransition(.numericText(countsDown: true))
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .accessibilityIdentifier("session.timer")
                Text("Ends at about \(Date.now.addingTimeInterval(Double(timeLeft)), format: .dateTime.hour().minute())")
                    .font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            }
            if store.preferences.vestDebugEnabled == true {
                Button { showsVestDebug = true } label: {
                    Label("Vest debug", systemImage: "ladybug")
                        .font(.body.weight(.semibold))
                        .padding(.vertical, 12).padding(.horizontal, 16)
                        .glassEffect(.regular, in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.top, 20)
                .accessibilityIdentifier("session.vestDebug")
            }
            if model.isMoving {
                movementWarning.padding(.top, 26).padding(.horizontal, 15)
                Spacer(minLength: 24)
            } else {
                Spacer(minLength: 32)
                // A status, not a control: no capsule or glass, so it can't be mistaken for Stop or a button.
                Label {
                    Text("All good, keep \(childName) calm and still")
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                }
                .font(.body.weight(.medium)).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isStaticText)
                .padding(.bottom, 62)
            }
        }
        .frame(minHeight: max(420, minHeight), alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("session.movement")
        .onTapGesture(count: 2) { simulate(.childMoves, in: .movement) }
    }

    private var movementWarning: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("ATTENTION", systemImage: "exclamationmark.circle.fill")
                .font(.subheadline).foregroundStyle(.black).padding(.horizontal, 18).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading).background(Color.baymoAttention)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "figure.walk").font(.title2)
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(childName) is moving").font(.headline)
                    Text("Help \(childName) get comfortable and keep still. Moving can stop the vest from reading their heart clearly.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding(16)
        }.background(Color.baymoBackground).clipShape(.rect(cornerRadius: 22))
    }

    private var saving: some View {
        let comparing = flow.source is SimulatedVestSource && flow.demoResult?.comparison != nil
        return VStack(spacing: 10) {
            Text(comparing ? "Comparing with \(childName)'s\nusual heart rhythm..." : "Recording complete")
                .font(.title.bold()).foregroundStyle(.primary)
                .accessibilityIdentifier("recording.complete.title")
                .frame(maxWidth: 319)
            VStack(spacing: 8) {
                Text(comparing
                     ? "You can now remove the vest from your child while we compare the results with \(childName)'s baseline ECG."
                     : "You can now remove the vest from your child while we save the ECG on this phone.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: 319)
            }
            BaymoIllustration(name: "MotherComparing", height: 407)
                .frame(maxWidth: 341).padding(.top, 38)
        }
        .padding(.top, 64).padding(.bottom, 32)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
    }

    private var connectionInterrupted: Bool {
        model.stage == .signalLost(.connection) || (model.stage == .failed && resultFailure?.layer == .received)
    }

    private var interrupted: some View {
        VStack(spacing: 24) {
            if connectionInterrupted {
                VestConnectionIllustration(connected: false, showsConnectionLoss: true).frame(height: 135)
            } else {
                SensorDiagram(states: diagramStates, childName: childName, height: 150, usesVestLocations: true)
                    .frame(maxWidth: 270)
                    .frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(connectionInterrupted ? "Vest Disconnected" : "Signal Lost").font(.title.bold())
                    Text(connectionInterrupted ? "The recording stopped because the vest lost its connection." : "The recording stopped because the vest stopped picking up the heart rhythm.")
                        .font(.body).foregroundStyle(.secondary)
                }
                BaymoInstructionSteps(steps: recoverySteps)
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
        }.padding(.top, 26)
    }

    private var recoverySteps: [(title: String, detail: String)] {
        if connectionInterrupted {
            return [("1. Switch the vest on", "Check the vest is switched on."),
                    ("2. Keep your phone nearby", "Place your phone next to the vest for a better connection."),
                    ("3. Start Again", "The recording restarts from 0:00.")]
        }
        return [("1. Check the electrodes", "Make sure each electrode sits flat on \(childName)'s skin and hasn’t moved."),
                ("2. Start Again", "Keep \(childName) still and relaxed. The recording restarts from 0:00.")]
    }

    /// Prototype only: while recording with the simulated vest, a double tap on a block makes its problem happen, and a
    /// double tap on the highlighted block puts it right. A problem also clears by itself after a few seconds.
    private func simulate(_ problem: SimulatedEvent, in block: SessionBlock) {
        guard store.allowsDemoControls, let vest = flow.source as? SimulatedVestSource else { return }
        switch model.stage {
        case .recording: vest.simulate(blocks[block] == .needsFixing ? .allGood : problem)
        case .signalLost: vest.simulate(blocks[block] == .needsFixing ? .allGood : problem)
        case .checking, .ready, .checkingResult, .failed: break
        }
    }

    /// Each electrode's state on the diagram.
    private var diagramStates: [Electrode: CheckRowState] {
        func marking(_ loose: [Electrode]) -> [Electrode: CheckRowState] {
            Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, loose.contains($0) ? .failed : .passed) })
        }
        switch model.stage {
        case .checking:
            // The belt has no per-electrode report. A connection shows every electrode in place.
            if !reportsElectrodeContact, status?.isConnected == true { return marking([]) }
            return (status?.electrodeContact ?? [:]).mapValues { $0 ? .passed : .failed }
        case .signalLost(.sensors(let loose)):
            return marking(loose)
        case .signalLost(.connection):
            return [:]
        case .failed:
            return marking(resultFailure?.report?.looseElectrodes ?? [])
        case .ready, .recording, .checkingResult:
            return marking([])
        }
    }

    /// The highlighted block's problem and fix, in the existing signal-check wording.
    private var signalProblem: SignalProblem? {
        switch model.stage {
        case .checking:
            guard let layer = checkFailedLayer else { return nil }
            let loose = (status?.electrodeContact ?? [:]).filter { !$0.value }.keys.sorted { $0.number < $1.number }
            return layer.problem(for: flow.device, childName: childName, electrodes: loose)
                .explaining(layer == .received ? startError : nil)
        case .signalLost(.sensors(let loose)):
            return SignalLayer.electrodes.problem(for: flow.device, childName: childName, electrodes: loose)
        case .signalLost(.connection):
            return SignalLayer.received.problem(for: flow.device, childName: childName, electrodes: [])
        case .failed:
            guard let resultFailure else { return nil }
            let report = resultFailure.report
            return resultFailure.layer.problem(
                for: flow.device,
                stage: .recording,
                childName: childName,
                electrodes: report?.looseElectrodes ?? [],
                shortRecording: report?.isTooShort == true ? report?.duration : nil
            ).explaining(resultFailure.layer == .received ? resultFailure.error : nil)
        case .ready, .recording, .checkingResult:
            return nil
        }
    }

    // MARK: - Actions

    @ViewBuilder
    private var actions: some View {
        switch model.stage {
        case .checking, .ready:
            if model.stage == .ready {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Calm and rested", systemImage: "moon.stars").font(.headline)
                        Spacer()
                        Label(formattedDuration(Double(model.total)), systemImage: "clock").font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Start when \(childName) is relaxed, for example sitting down with a favourite show.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.bottom, 10)
            }
            Button(action: startRecording) {
                Text("Start Recording").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .disabled(model.stage != .ready)
            .accessibilityIdentifier("signal.start")
        case .signalLost, .failed:
            Button(action: recordAgain) { Text("Record Again").frame(maxWidth: .infinity) }
                .wideProminentButton().accessibilityIdentifier("session.giveUp")
            Button { flow.close() } label: { Text("Back to Today").frame(maxWidth: .infinity) }
                .wideButton()
        case .recording, .checkingResult: EmptyView()
        }
    }

    private func checkAgain() {
        // The parent has fixed it: the scenario has played out.
        store.consumeScenario()
        restartCheck()
    }

    /// Discards this attempt and goes back to the check.
    private func recordAgain() {
        store.consumeScenario(for: flow.source?.capabilities)
        restartCheck()
    }

    private func restartCheck() {
        attempts += 1
        withAnimation {
            model.restart()
            status = nil
            checkFinished = false
            startError = nil
            resultFailure = nil
        }
        run = .check(attempt: attempts)
    }

    private func startRecording() {
        attempts += 1
        run = .record(attempt: attempts)
    }

    /// Schedules the off-screen warning, or cancels it once the warning clears or Baymo is back on screen.
    private func updateAlertNotification() {
        guard let pending = offScreenAlert else {
            if notifiedAlert != nil {
                SessionAlertNotifier.cancel()
                notifiedAlert = nil
            }
            return
        }
        guard pending.alert != notifiedAlert else { return }
        notifiedAlert = pending.alert
        SessionAlertNotifier.schedule(pending.alert, childName: childName,
                                      after: SessionAlertNotifier.delay(since: pending.since, now: .now))
    }

    /// The Lock Screen and Dynamic Island follow the recording screen. A stopped recording stays there for a while.
    private func updateLiveActivity() {
        guard let state = CheckActivityContent.state(stage: model.stage, isMoving: model.isMoving, elapsed: model.elapsed,
                                                     total: model.total, childName: childName, now: .now) else { return }
        let darkMode = store.preferences.darkMode == true
        if model.stage == .failed {
            liveActivity.end(state, darkMode: darkMode)
        } else {
            liveActivity.show(state, childName: childName, darkMode: darkMode)
        }
    }

    // MARK: - Running

    /// The live check: the blocks fill in from the vest's status. A problem that gets fixed passes by itself.
    private func runCheck() async {
        status = nil
        checkFinished = false
        guard let reporter else { return }
        do {
            try await reporter.prepare()
        } catch {
            if Task.isCancelled { return }
            startError = error
            checkFinished = true
            return
        }
        let deadline = Task {
            try? await Task.sleep(for: store.liveCheckTimeout)
            if !Task.isCancelled { withAnimation { checkFinished = true } }
        }
        defer { deadline.cancel() }
        for await update in reporter.statusUpdates() {
            withAnimation { receive(update) }
            if checkPassed { break }
        }
        if Task.isCancelled { return }
        withAnimation {
            if checkPassed {
                model.checkPassed()
            } else {
                checkFinished = true
            }
        }
    }

    /// Records, starting again if the signal is lost, then checks the recording.
    private func record() async {
        guard let control = flow.source as? any ECGRecordingControl, let reporter else { return }
        model.followsVest = isExternalVest
        withAnimation { model.start() }
        do {
            try await control.prepare()
            try await control.startRecording(duration: .seconds(model.total))
        } catch {
            if Task.isCancelled { return }
            // Back to the check, with the vest block showing why.
            withAnimation {
                model.restart()
                status = nil
                startError = error
                checkFinished = true
            }
            return
        }
        let following = Task {
            for await update in reporter.statusUpdates() {
                withAnimation { receive(update) }
            }
        }
        defer { following.cancel() }
        var restarts = model.restarts
        // Counted by the clock, so seconds while iOS paused Baymo still count and the Lock Screen countdown stays right.
        var counted = Date.now
        while model.stage != .checkingResult {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            if let error = externalSessionFailure {
                resultFailure = .init(layer: .received, error: VestLinkError.invalid(error))
                model.fail()
                return
            }
            if isExternalVest {
                if let seconds = externalLiveDuration { model.reviseTotal(seconds) }
                if externalRecordingFinished {
                    withAnimation { model.completeFromVest() }
                    break
                }
            }
            let seconds = Int(Date.now.timeIntervalSince(counted))
            counted.addTimeInterval(TimeInterval(seconds))
            withAnimation { model.tick(seconds: seconds) }
            if model.restarts != restarts {
                // The signal came back after a loss: the vest drops what it recorded and starts again.
                restarts = model.restarts
                do {
                    try await control.restartRecording(duration: .seconds(model.total))
                } catch {
                    if Task.isCancelled { return }
                    await control.cancelRecording()
                    withAnimation {
                        model.restart()
                        status = nil
                        startError = error
                        checkFinished = true
                    }
                    return
                }
            }
        }
        following.cancel()
        await checkResult()
    }

    private func receive(_ update: DeviceStatus) {
        status = update
        model.receive(update)
    }

    /// Fetches, checks and analyses the recording, as the check screen does, then shows the result.
    private func checkResult() async {
        vestFlowTrace("UI Recording Complete; fetching saved signal")
        guard let outcome = await FinishedRecordingCheck.run(flow: flow, store: store) else { return }
        switch outcome {
        case .passed(let result):
            vestFlowTrace("Capture validation passed")
            // Let the scripted comparison screen be visible during the on-phone demo.
            if flow.source is SimulatedVestSource, flow.demoResult?.comparison != nil {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            liveActivity.end(CheckActivityContent.saved, darkMode: store.preferences.darkMode == true)
            flow.finish(with: result, store: store)
        case .failed(let failure):
            vestFlowTrace("Capture validation failed: \(String(describing: failure.error))")
            withAnimation {
                resultFailure = failure
                model.fail()
            }
        }
    }
}

private func minutesSeconds(_ seconds: Int) -> String {
    String(format: "%02d:%02d", max(seconds, 0) / 60, max(seconds, 0) % 60)
}

/// Keep the open menu independent of countdown redraws and their numeric animations.
private struct DemoRecordingControls: View, Equatable {
    let source: SimulatedVestSource
    let looseElectrode: Electrode

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.source === rhs.source && lhs.looseElectrode == rhs.looseElectrode
    }

    var body: some View {
        Menu("Demo", systemImage: "slider.horizontal.3") {
            Button("Child moving") { source.simulate(.childMoves) }
                .accessibilityIdentifier("demo.live.movement")
            Button("Electrode loses contact") { source.simulate(.sensorOff(looseElectrode)) }
                .accessibilityIdentifier("demo.live.electrode")
            Button("Vest disconnects") { source.simulate(.vestDisconnects) }
                .accessibilityIdentifier("demo.live.disconnect")
            Button("All good again") { source.simulate(.allGood) }
                .accessibilityIdentifier("demo.live.restore")
        }.accessibilityIdentifier("demo.live")
    }
}

/// "Recording" with three dots that appear one at a time and start again, so the parent can see it's
/// still recording. Every dot keeps its space, so the word never shifts. Static with Reduce Motion.
struct RecordingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.45)) { context in
            let shown = reduceMotion ? 3 : Int(context.date.timeIntervalSinceReferenceDate / 0.45) % 4
            HStack(spacing: 0) {
                Text("Recording")
                ForEach(0..<3, id: \.self) { index in
                    Text(".").opacity(index < shown ? 1 : 0)
                }
            }
            .animation(.easeOut(duration: 0.2), value: shown)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recording")
    }
}
