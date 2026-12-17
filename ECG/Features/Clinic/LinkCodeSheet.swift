import Observation
import SwiftUI

/// Looks for the Mac that is showing a link code. A code is applied only after `link`, `complete`, and a sent `receipt`.
@MainActor
@Observable
final class ClinicLinkModel {
    enum Phase: Equatable {
        case idle
        case connecting
        case linked
        case failed
    }

    private(set) var phase: Phase = .idle
    private(set) var payload: ClinicLinkPayload?
    private var session: ClinicNearbySession?
    private var inbox = ClinicWireInbox()
    private var exchange = ClinicLinkExchange()
    private var generation = 0
    private var timeout: Task<Void, Never>?
    private var pendingCode = ""

    /// `allowsNetwork` is false in UI tests, which have no Mac. They show the design error immediately.
    func start(code: String, allowsNetwork: Bool) {
        stop()
        exchange = ClinicLinkExchange()
        inbox = ClinicWireInbox()
        payload = nil
        pendingCode = code
        guard allowsNetwork, ClinicNearbyCode.isWellFormed(code) else {
            phase = .failed
            return
        }
        generation += 1
        let generation = generation
        phase = .connecting
        openSession(generation: generation)
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard let self, self.generation == generation, self.phase == .connecting else { return }
            self.fail()
        }
    }

    func stop() {
        generation += 1
        timeout?.cancel()
        timeout = nil
        session?.stop()
        session = nil
        if phase == .connecting {
            phase = .idle
        }
    }

    private func openSession(generation: Int) {
        session?.stop()
        inbox = ClinicWireInbox()
        let session = ClinicNearbySession(mode: .browseLink) { [weak self] event in
            guard let self, self.generation == generation, self.session === session else { return }
            self.handle(event)
        }
        self.session = session
        session.start()
    }

    /// A handshake that drops before the Mac accepts the code is not a finished attempt.
    private func retryHandshake() {
        guard phase == .connecting, !exchange.hasAcceptedCode else { return }
        exchange = ClinicLinkExchange()
        openSession(generation: generation)
    }

    private func handle(_ event: ClinicTransportEvent) {
        guard phase == .connecting else { return }
        switch event {
        case .ready:
            do {
                try session?.send(ClinicWireMessage.code(pendingCode))
            } catch {
                retryHandshake()
            }
        case .peerLost:
            if exchange.hasAcceptedCode {
                fail()
            } else {
                retryHandshake()
            }
        case .startFailed:
            fail()
        case .data(let data):
            receive(data)
        }
    }

    private func receive(_ data: Data) {
        guard phase == .connecting else { return }
        do {
            guard let incoming = try inbox.take(data) else { return }
            switch exchange.receive(incoming) {
            case .waiting, .ignored:
                break
            case .rejected, .failed:
                fail()
            case .finished(let payload):
                succeed(payload)
            }
        } catch {
            fail()
        }
    }

    private func succeed(_ payload: ClinicLinkPayload) {
        guard phase == .connecting, let live = session else {
            fail()
            return
        }
        do {
            try live.send(ClinicWireMessage.receipt())
        } catch {
            fail()
            return
        }
        self.payload = payload
        phase = .linked
        generation += 1
        timeout?.cancel()
        session = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            live.stop()
        }
    }

    private func fail() {
        guard phase == .connecting else { return }
        payload = nil
        phase = .failed
        generation += 1
        timeout?.cancel()
        session?.stop()
        session = nil
    }
}

/// A later link from the profile. The same 6-digit code the Mac is showing.
struct LinkCodeSheet: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model = ClinicLinkModel()
    @State private var code = ""
    @FocusState private var codeFocused: Bool

    private func submit() {
        guard code.count == ClinicTransfer.codeDigitCount, model.phase != .connecting else { return }
        model.start(code: code, allowsNetwork: !store.isUITesting)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Enter Doctor Code")
                        .font(.title.bold()).foregroundStyle(.tint)
                    Text(ClinicLinkCopy.subtitle)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                DoctorCodeField(code: $code, isInvalid: model.phase == .failed, focused: $codeFocused,
                                identifier: "clinic.linkCode") { submit() }
                if model.phase == .connecting {
                    Label { Text(ClinicLinkCopy.connecting) } icon: { ProgressView().controlSize(.small) }
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if model.phase == .failed {
                    DoctorCodeError()
                }
                Spacer(minLength: 0)
            }
            .padding(24)
            .background { BaymoBackground() }
            .navigationTitle("Link phone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .actionBar {
                Label(ClinicLinkCopy.privacy, systemImage: "lock")
                    .font(.footnote).foregroundStyle(.secondary)
                Button(action: submit) {
                    Text(model.phase == .connecting ? "Connecting…" : "Continue").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .disabled(code.count != ClinicTransfer.codeDigitCount || model.phase == .connecting)
                .accessibilityIdentifier("clinic.linkContinue")
            }
            .onAppear { codeFocused = true }
            .onChange(of: model.phase) { _, phase in
                guard phase == .linked, let payload = model.payload else { return }
                store.applyClinicLink(payload)
                dismiss()
            }
            .onDisappear { model.stop() }
        }
    }
}

/// The doctor's 6-digit code as six boxes, typed through one hidden field so paste and one-time codes still work.
/// Shared by onboarding and Link phone, so the same task looks the same everywhere.
struct DoctorCodeField: View {
    @Binding var code: String
    var isInvalid = false
    var focused: FocusState<Bool>.Binding
    var identifier = "doctorCode"
    var onSubmit: () -> Void = {}

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .accessibilityLabel("Doctor code")
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .autocorrectionDisabled()
                .focused(focused)
                .foregroundStyle(.clear).tint(.clear)
                .frame(height: 59).contentShape(Rectangle())
                .accessibilityIdentifier(identifier)
                .onChange(of: code) { _, value in
                    let digits = ClinicNearbyCode.digits(from: value)
                    if digits != value { code = digits }
                }
                .submitLabel(.continue)
                .onSubmit(onSubmit)
            HStack(spacing: 7) {
                ForEach(0..<ClinicTransfer.codeDigitCount, id: \.self) { index in
                    let characters = Array(code)
                    let isNext = (focused.wrappedValue || code.isEmpty) && index == min(code.count, ClinicTransfer.codeDigitCount - 1)
                    Text(index < characters.count ? String(characters[index]) : " ")
                        .font(.title2.monospaced())
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity).frame(height: 59)
                        .background(Color(light: 0xECECEC, dark: 0x27353B), in: .rect(cornerRadius: 15))
                        .overlay {
                            RoundedRectangle(cornerRadius: 15)
                                .stroke(isInvalid ? Color.red : Color.accentColor, lineWidth: isInvalid || isNext ? 1 : 0)
                        }
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The wrong-code message: an icon as well as red text, so colour is never the only signal.
struct DoctorCodeError: View {
    var body: some View {
        Label {
            Text(ClinicLinkCopy.unmatched).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
        }
        .font(.footnote).foregroundStyle(.red)
    }
}
