import SwiftUI

/// State for one pass through the guided recording flow.
@Observable
final class RecordingFlow {
    enum Step: Hashable {
        case guide
        /// A source that reports its status but doesn't start recordings.
        case liveCheck
        /// A source that starts recordings but doesn't report its status.
        case record
        /// A source that reports its status and starts recordings: check, record and pause on one screen.
        case session
        case check
        case result
        case practiceDone
    }

    /// Practice with the nurse at the first visit: nothing is saved and there's no result.
    let isPractice: Bool
    /// Why this attempt is made: normally `.scheduled`; the plan decides if it counts as a check or an extra.
    let context: RecordingContext
    /// The diary entry this attempt belongs to, for a recording made from a note.
    let diaryEntryID: UUID?
    var path: [Step] = []
    var readyItems: Set<ReadyItem> = []
    var savedEntryID: RecordingEntry.ID?
    private(set) var demoResult: DemoResultChoice?
    var showEmergency = false
    /// Only recordings that start after this belong to this attempt.
    var searchStart = Date.now
    /// The device this attempt uses. Set when the parent continues from Get ready.
    var device = RecordingDevice.vest
    /// Where this attempt's recording comes from.
    var source: (any ECGSource)?

    /// Closes the whole full-screen flow. Set by `RecordingFlowView`.
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var onPracticeDone: () -> Void = {}

    init(isPractice: Bool = false, context: RecordingContext = .scheduled, diaryEntryID: UUID? = nil) {
        self.isPractice = isPractice
        self.context = context
        self.diaryEntryID = diaryEntryID
    }

    /// The flow follows what the source can do, not which device it is.
    static func step(after step: Step, capabilities: SourceCapabilities) -> Step {
        switch step {
        case .guide:
            switch (capabilities.reportsStatus, capabilities.controlsRecording) {
            case (true, true): return .session
            case (true, false): return .liveCheck
            case (false, true): return .record
            case (false, false): return .check
            }
        case .liveCheck:
            return capabilities.controlsRecording ? .record : .check
        default:
            return .check
        }
    }

    /// Starts an attempt with `device`: the guide first when `guided`, otherwise its first check.
    /// The search start stays at the flow's start, because parents often record on the watch first.
    func start(with device: RecordingDevice, store: DemoStore, guided: Bool, file: URL? = nil) {
        configure(with: device, store: store, file: file)
        guard let source else { return }
        path.append(guided ? .guide : Self.step(after: .guide, capabilities: source.capabilities))
    }

    /// Prepares the root vest screen without introducing an intermediate device chooser.
    func configure(with device: RecordingDevice, store: DemoStore, file: URL? = nil) {
        self.device = device
        let source = store.makeSource(for: device)
        if let file, let chooser = source as? any ECGFileChoosing {
            chooser.chosenFile = file
        }
        self.source = source
        demoResult = source is SimulatedVestSource ? store.preferences.demoResult ?? (store.scenario == .normal ? .usual : .savedOnly) : nil
    }

    /// Home's Start, past Get ready: the chosen device's first step straight away.
    func startNow(store: DemoStore) {
        start(with: store.chosenDevice, store: store, guided: false)
    }

    /// "Choose another file": the source reads the new file on its next `prepare()`.
    func chooseFile(_ url: URL) {
        (source as? any ECGFileChoosing)?.chosenFile = url
    }

    func advance(from step: Step) {
        guard let source else { return }
        path.append(Self.step(after: step, capabilities: source.capabilities))
    }

    /// Start a fresh attempt while retaining the completed recording in History.
    func restart() {
        savedEntryID = nil
        readyItems = []
        searchStart = .now
        source = nil
        path = []
    }

    /// Saves the checked recording and shows the result. Practice recordings are never saved.
    func finish(with result: PendingResult, store: DemoStore) {
        guard savedEntryID == nil else { return }
        guard !isPractice else {
            path.append(.practiceDone)
            return
        }
        let signs = diaryEntryID.flatMap { id in store.diary.first { $0.id == id }?.signs } ?? []
        var entry = result.entry(date: .now, notes: "", symptoms: signs, context: context, diaryEntryID: diaryEntryID)
        var demoBaselineID: UUID?
        if store.allowsSimulatorDemo {
            let outcome = (source as? BluetoothVestSource)?.captureDemoOutcome
                ?? (source as? ExternalVestSource)?.captureDemoOutcome
            if let outcome { demoResult = DemoResultChoice(simulator: outcome) }
        }
        if let demoResult, demoResult.comparison != nil,
           entry.origin == .simulated, result.recording?.origin == .simulated {
            demoBaselineID = try? store.ensureDemoBaseline()
            if demoBaselineID != nil { entry.status = demoResult.scriptedStatus }
        }
        store.save(entry, recording: result.recording, demoBaselineID: demoBaselineID,
                   demoComparison: demoResult?.comparison ?? .noSignificantChange)
        savedEntryID = entry.id
        vestFlowTrace("ECG saved; opening result")
        path.append(.result)
        vestFlowTrace("Result path=\(path) flow=\(ObjectIdentifier(self))")
    }
}

struct RecordingFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DemoStore.self) private var store
    @State private var flow: RecordingFlow
    private let onPracticeDone: () -> Void

    /// `startingNowWith`: skips Get ready and opens the chosen device's first step, for Home's Start once
    /// the device needs no guide.
    init(
        isPractice: Bool = false,
        context: RecordingContext = .scheduled,
        diaryEntryID: UUID? = nil,
        startingNowWith store: DemoStore? = nil,
        onPracticeDone: @escaping () -> Void = {}
    ) {
        let flow = RecordingFlow(isPractice: isPractice, context: context, diaryEntryID: diaryEntryID)
        if let store {
            flow.startNow(store: store)
        }
        _flow = State(initialValue: flow)
        self.onPracticeDone = onPracticeDone
    }

    /// Opens a flow that already points at a saved result, including facilitator preview and `-previewResult`.
    init(flow: RecordingFlow) {
        _flow = State(initialValue: flow)
        onPracticeDone = {}
    }

    var body: some View {
        NavigationStack(path: $flow.path) {
            GetReadyView()
                .navigationDestination(for: RecordingFlow.Step.self) { step in
                    switch step {
                    case .guide: guide
                    case .liveCheck: LiveCheckView()
                    case .record: RecordView()
                    case .session: SessionView(total: store.recordingSeconds)
                    case .check: RecordingCheckView()
                    case .result: ResultView()
                    case .practiceDone: PracticeDoneView()
                    }
                }
        }
        .environment(flow)
        .fullScreenCover(isPresented: $flow.showEmergency) { EmergencyView() }
        .onAppear {
            vestFlowTrace("Recording flow appeared id=\(ObjectIdentifier(flow))")
            flow.close = { dismiss() }
            flow.onPracticeDone = onPracticeDone
        }
        .onDisappear {
            vestFlowTrace("Recording flow disappeared id=\(ObjectIdentifier(flow))")
            let control = flow.source as? any ECGRecordingControl
            Task { await control?.cancelRecording() }
        }
    }

    @ViewBuilder
    private var guide: some View {
        let next = flow.source.map { RecordingFlow.step(after: .guide, capabilities: $0.capabilities) } ?? .check
        switch flow.device {
        case .vest:
            StepGuideView(
                title: "Put on the vest",
                steps: DeviceGuide.vestSteps(childName: store.child.firstName, position: store.plan.position),
                finishTitle: next == .liveCheck || next == .session ? "Check the vest" : "Get recording"
            ) {
                flow.advance(from: .guide)
            }
        case .appleWatch:
            StepGuideView(
                title: "Apple Watch",
                steps: DeviceGuide.watchSteps(childName: store.child.firstName, position: store.plan.position),
                finishTitle: "Get recording"
            ) {
                flow.advance(from: .guide)
            }
        case .otherDevice:
            // No guide for an unknown device: go straight on.
            Color.clear.onAppear { flow.advance(from: .guide) }
        }
    }
}

enum FlowLeadingAction {
    case cancel
    case stopRecording
    case none
}

/// Shared toolbar for every recording step: a way out, and Emergency help.
struct FlowToolbar: ViewModifier {
    @Environment(RecordingFlow.self) private var flow
    let leading: FlowLeadingAction
    let hidesBackButton: Bool

    @State private var confirmStop = false

    /// One way out per screen: the close button only shows where there is no back button.
    static func showsClose(leading: FlowLeadingAction, hidesBackButton: Bool, isRoot: Bool) -> Bool {
        leading == .cancel && (isRoot || hidesBackButton)
    }

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(hidesBackButton)
            .toolbar {
                if Self.showsClose(leading: leading, hidesBackButton: hidesBackButton, isRoot: flow.path.isEmpty) {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { flow.close() }
                            .accessibilityIdentifier("flow.cancel")
                    }
                }
                if leading == .stopRecording {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Stop") { confirmStop = true }
                    }
                }
            }
            // An alert, not a popover: both choices stay visible, and Keep Recording is the safe default.
            .alert("Stop recording?", isPresented: $confirmStop) {
                Button("Keep Recording", role: .cancel) {}
                Button("Stop Recording", role: .destructive) { flow.close() }
            } message: {
                Text("This recording won't be saved.")
            }
    }
}

extension View {
    func flowToolbar(_ leading: FlowLeadingAction = .cancel, hidesBackButton: Bool = false) -> some View {
        modifier(FlowToolbar(leading: leading, hidesBackButton: hidesBackButton))
    }
}

