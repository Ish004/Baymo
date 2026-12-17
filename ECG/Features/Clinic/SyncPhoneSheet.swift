import Observation
import SwiftUI

/// The phone shows a sync code and advertises until the Mac joins. The cursor moves only after `receipt`.
@MainActor
@Observable
final class ClinicSyncModel {
    enum Phase: Equatable {
        case waiting
        case sending
        case finished
        case stopped
        case failed
    }

    private(set) var phase: Phase = .waiting
    private(set) var code: String
    private(set) var issuedAt: Date
    private(set) var now = Date()
    private(set) var codeError: ClinicCodeFailure?
    private(set) var failureMessage = ""
    private(set) var recordingsSent = 0
    private(set) var recordingTotal = 0
    private(set) var journalSent = 0
    private(set) var journalTotal = 0

    private var session: ClinicNearbySession?
    private var inbox = ClinicWireInbox()
    private var generation = 0
    private var stopRequested = false
    private var commit = ClinicTransferCommit()
    private var pendingSync: ClinicSyncPayload?

    init() {
        code = ClinicNearbyCode.make()
        issuedAt = .now
    }

    func start() {
        guard session == nil, phase == .waiting || phase == .failed || phase == .stopped else { return }
        stopRequested = false
        commit = ClinicTransferCommit()
        pendingSync = nil
        codeError = nil
        failureMessage = ""
        recordingsSent = 0
        journalSent = 0
        recordingTotal = 0
        journalTotal = 0
        inbox = ClinicWireInbox()
        phase = .waiting
        generation += 1
        let generation = generation
        let session = ClinicNearbySession(mode: .advertiseSync) { [weak self] event in
            guard let self, self.generation == generation else { return }
            self.handle(event)
        }
        self.session = session
        session.start()
    }

    func tick() {
        now = .now
        // An expired code renews itself, so the parent never needs a New Code button.
        if phase == .waiting, ClinicNearbyCode.remaining(issuedAt: issuedAt, now: now) <= 0 {
            issueNewCode()
        }
    }

    func issueNewCode() {
        guard phase == .waiting || phase == .failed || phase == .stopped else { return }
        shutdown()
        code = ClinicNearbyCode.make()
        issuedAt = .now
        now = .now
        phase = .waiting
        start()
    }

    func stop() {
        guard phase == .waiting || phase == .sending else { return }
        stopRequested = true
        phase = .stopped
        shutdown()
    }

    func leave() {
        if phase == .sending {
            stopRequested = true
            phase = .stopped
        }
        shutdown()
    }

    private func handle(_ event: ClinicTransportEvent) {
        switch event {
        case .ready:
            break
        case .peerLost:
            if phase == .waiting {
                reopenAdvertise()
                return
            }
            guard phase == .sending else { return }
            commit.noteCancelledOrDropped()
            pendingSync = nil
            failureMessage = "The Mac disconnected before the sync finished."
            phase = .failed
            shutdown()
        case .startFailed(let message):
            guard phase == .waiting else { return }
            failureMessage = message
            phase = .failed
            shutdown()
        case .data(let data):
            receive(data)
        }
    }

    private func receive(_ data: Data) {
        guard phase == .waiting || phase == .sending else { return }
        do {
            guard let incoming = try inbox.take(data) else { return }
            switch incoming {
            case .code(let entered):
                judge(entered)
            case .cancel:
                commit.noteCancelledOrDropped()
                pendingSync = nil
                stopRequested = true
                phase = .stopped
                shutdown()
            case .receipt:
                finishAfterReceipt()
            default:
                break
            }
        } catch {
            failureMessage = "The Mac sent a message this phone could not read."
            phase = .failed
            shutdown()
        }
    }

    private func judge(_ entered: String) {
        guard phase == .waiting else { return }
        if ClinicTransfer.codeIsExpired(issuedAt: issuedAt, now: .now) {
            reject(.expired)
            return
        }
        guard ClinicNearbyCode.isWellFormed(entered), entered == code else {
            reject(.mismatch)
            return
        }
        sendHistory()
    }

    private func reject(_ reason: ClinicCodeFailure) {
        guard phase == .waiting else { return }
        codeError = reason
        try? session?.send(ClinicWireMessage.codeResult(accepted: false, reason: reason))
        session?.disconnectPeers()
        inbox = ClinicWireInbox()
    }

    private func sendHistory() {
        phase = .sending
        codeError = nil
        let generation = generation
        Task { @MainActor in
            guard let session = self.session, self.generation == generation else { return }
            let payload = ClinicSyncSender.current()
            self.recordingTotal = payload.recordingCount
            self.journalTotal = payload.diaryCount
            do {
                try session.send(ClinicWireMessage.codeResult(accepted: true, reason: nil))
                guard self.canContinue(generation) else { return }
                try session.send(ClinicWireMessage.syncManifest(payload))
                for (index, recording) in payload.recordings.enumerated() {
                    guard self.canContinue(generation) else { return }
                    try session.send(ClinicWireMessage.recording(recording, index: index, count: payload.recordingCount))
                    self.recordingsSent = index + 1
                }
                for (index, entry) in payload.diary.enumerated() {
                    guard self.canContinue(generation) else { return }
                    try session.send(ClinicWireMessage.diary(entry, index: index, count: payload.diaryCount))
                    self.journalSent = index + 1
                }
                guard self.canContinue(generation) else { return }
                try session.send(ClinicWireMessage.complete())
                self.pendingSync = payload
                self.commit.noteLocalComplete()
            } catch {
                guard self.phase == .sending else { return }
                self.failureMessage = "The sync could not be sent."
                self.phase = .failed
                self.shutdown()
            }
        }
    }

    private func finishAfterReceipt() {
        guard phase == .sending, commit.noteReceipt(), let pendingSync else { return }
        ClinicSyncSender.advanceCursor(payload: pendingSync, completedAt: .now)
        self.pendingSync = nil
        phase = .finished
        let live = session
        generation += 1
        session = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            live?.stop()
        }
    }

    /// A dropped invitation before the Mac's code is accepted is not a finished sync.
    private func reopenAdvertise() {
        guard phase == .waiting, !stopRequested else { return }
        generation += 1
        let generation = generation
        let old = session
        session = nil
        old?.stop()
        inbox = ClinicWireInbox()
        let session = ClinicNearbySession(mode: .advertiseSync) { [weak self] event in
            guard let self, self.generation == generation else { return }
            self.handle(event)
        }
        self.session = session
        session.start()
    }

    private func canContinue(_ generation: Int) -> Bool {
        self.generation == generation && phase == .sending && !stopRequested
    }

    private func shutdown() {
        generation += 1
        session?.stop()
        session = nil
    }
}

/// Reads and writes the live store from the sync send. Kept separate so the sheet does not own the store.
@MainActor
enum ClinicSyncSender {
    private static var store: DemoStore?

    static func use(_ store: DemoStore) {
        self.store = store
    }

    static func current(at now: Date = .now) -> ClinicSyncPayload {
        store?.clinicSyncPayload(at: now) ?? ClinicSyncPayload(
            childID: UUID(),
            newerThan: nil,
            recordings: [],
            diary: []
        )
    }

    static func advanceCursor(payload: ClinicSyncPayload, completedAt: Date) {
        store?.advanceClinicCursor(payload: payload, completedAt: completedAt)
    }
}

struct SyncPhoneSheet: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var model = ClinicSyncModel()
    @ScaledMetric(relativeTo: .largeTitle) private var codeSize = 60

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                switch model.phase {
                case .waiting:
                    waiting
                case .sending:
                    sending
                case .finished:
                    finished
                case .stopped:
                    ended(title: "Sync stopped", detail: "Items already sent stay on the Mac. The last sync date was not changed.")
                case .failed:
                    ended(title: "Sync failed", detail: model.failureMessage.isEmpty ? "The sync did not finish." : model.failureMessage)
                }
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 0)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(280), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baymoBackground)
        .task {
            ClinicSyncSender.use(store)
            model.start()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { break }
                model.tick()
            }
        }
        .onDisappear { model.leave() }
    }

    private var waiting: some View {
        Group {
            VStack(spacing: 5) {
                Text("Sync with Doctors").font(.title.bold())
                Text("Share code with your doctor at clinic")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                Text(ClinicNearbyCode.grouped(model.code))
                    .font(.system(size: codeSize, weight: .regular))
                    .monospacedDigit().tracking(5)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("clinic.syncCode")
                    .accessibilityLabel("Sync code \(model.code)")
                Text("Expires in \(ClinicNearbyCode.countdown(issuedAt: model.issuedAt, now: model.now))")
                    .monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("clinic.syncExpiry")
            }
            .padding(.top, 24)
            if let codeError = model.codeError {
                Text(codeError.message).foregroundStyle(.red)
            }
            // No New Code or Stop: the code renews itself and closing the sheet stops syncing.
        }
    }

    private var sending: some View {
        Group {
            Text("Syncing").font(.title.bold())
            if model.recordingTotal + model.journalTotal > 0 {
                ProgressView(value: Double(model.recordingsSent + model.journalSent),
                             total: Double(model.recordingTotal + model.journalTotal))
            } else {
                ProgressView()
            }
            VStack(spacing: 8) {
                Text("Recordings \(model.recordingsSent) of \(model.recordingTotal)")
                Text("Journal \(model.journalSent) of \(model.journalTotal)")
            }.monospacedDigit().foregroundStyle(.secondary)
            Button(role: .destructive) { model.stop() } label: {
                Text("Stop Sync").frame(maxWidth: .infinity)
            }.wideProminentButton(tint: .red)
        }
    }

    private var finished: some View {
        Group {
            Text("Sync finished").font(.title.bold())
            VStack(spacing: 8) {
                Text("\(model.recordingsSent) recordings")
                Text("\(model.journalSent) journal entries")
            }.foregroundStyle(.secondary)
            doneButton
        }
    }

    private func ended(title: String, detail: String) -> some View {
        Group {
            Text(title).font(.title.bold())
            Text(detail).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            buttonRow {
                Button { model.issueNewCode() } label: {
                    Text("Try Again").frame(maxWidth: .infinity)
                }.wideButton().accessibilityIdentifier("clinic.retrySync")
                doneButton
            }
        }
    }

    private var doneButton: some View {
        Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
            .wideProminentButton().accessibilityIdentifier("clinic.syncDone")
    }

    private func buttonRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout { content() }.padding(.top, 12)
    }
}
