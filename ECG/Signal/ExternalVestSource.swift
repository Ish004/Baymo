import Foundation
import Network
import Observation

@Observable
final class ExternalVestSource: ECGStatusReporting, ECGRecordingControl {
    let device = RecordingDevice.vest
    let reportsHeartbeat = true
    private(set) var isPaired = false
    private(set) var peerName = "Vest Simulator"
    private(set) var connectionMessage = "Connect the simulator on your other phone."
    private(set) var receivedSamples = 0
    private(set) var battery: Int?
    /// Length of the open attempt, including a revision from the simulator.
    private(set) var liveDuration: Int?
    /// True once the simulator has finished this attempt.
    private(set) var recordingFinished = false
    @ObservationIgnored private var transport: VestTransport?
    @ObservationIgnored private var observers: [UUID: AsyncStream<DeviceStatus>.Continuation] = [:]
    @ObservationIgnored private var latest = DeviceStatus()
    @ObservationIgnored private var awaitedCommands: Set<UUID> = []
    @ObservationIgnored private var expectedStart: (command: UUID, seconds: Int)?
    @ObservationIgnored private var pending: [UUID: VestMessage] = [:]
    @ObservationIgnored private var buffer: VestRecordingBuffer?
    @ObservationIgnored private var sessionID: UUID?
    @ObservationIgnored private var telemetrySamples: [ECGTelemetrySample] = []
    @ObservationIgnored private var startedOnPhone: Date?
    @ObservationIgnored private var finishedOnPhone: Date?
    @ObservationIgnored private var finishedContact: [Electrode: Bool]?
    @ObservationIgnored private var failure: VestLinkError?
    @ObservationIgnored private var lastMessageAt = ContinuousClock.now
    @ObservationIgnored private var watchdog: Task<Void, Never>?

    var captureDemoOutcome: VestDemoOutcome? { buffer?.metadata.demoOutcome }

    var sessionFailure: String? { failure?.localizedDescription }

    func connect(to endpoint: NWEndpoint, code: String) async throws {
        disconnect()
        failure = nil
        connectionMessage = "Connecting…"
        let peer = VestTransport(NWConnection(to: endpoint, using: .tcp))
        transport = peer
        let command = UUID()
        awaitedCommands.insert(command)
        peer.onReady = { [weak self, weak peer] in
            guard let self, let peer, self.transport === peer else { return }
            Task {
                do { try await peer.send(VestMessage(kind: .pair, commandID: command, code: code)) }
                catch { self.fail(error.localizedDescription) }
            }
        }
        peer.onMessage = { [weak self, weak peer] message in
            guard let self, self.transport === peer else { return }
            self.receive(message)
        }
        peer.onClose = { [weak self, weak peer] reason in
            guard let self, self.transport === peer else { return }
            self.isPaired = false
            self.fail(reason)
        }
        peer.start()
        do {
            let reply = try await waitForReply(command, timeout: .seconds(12))
            guard reply.kind == .paired, let telemetry = reply.telemetry, telemetry.valid else {
                throw VestLinkError.invalid("Invalid pairing response from simulator.")
            }
            peerName = reply.name ?? "Vest Simulator"
            isPaired = true; failure = nil
            connectionMessage = "Connected to \(peerName)"
            update(telemetry)
            startWatchdog()
        } catch {
            let reason = error.localizedDescription
            disconnect(); connectionMessage = reason
            throw error
        }
    }

    func disconnect() {
        let interrupted = sessionID != nil && buffer?.isFinished != true
        watchdog?.cancel(); watchdog = nil
        let old = transport; transport = nil
        old?.onClose = nil; old?.close()
        isPaired = false; buffer = nil; sessionID = nil; pending = [:]; awaitedCommands = []; expectedStart = nil
        failure = interrupted ? .disconnected : nil; battery = nil; receivedSamples = 0
        liveDuration = nil; recordingFinished = false
        connectionMessage = "Simulator disconnected"
        publish(DeviceStatus())
    }

    func interruptForBackground() {
        transport?.close(reason: "Recording interrupted because Baymo left the foreground. Reconnect and start a new recording.")
    }

    func prepare() async throws {
        guard isPaired else { throw VestLinkError.invalid("Connect Vest Simulator from Recording source first.") }
        if let failure { throw failure }
    }

    func startRecording(duration: Duration) async throws {
        try await prepare()
        guard let peer = transport else { throw VestLinkError.disconnected }
        let seconds = Int(duration.inSeconds.rounded(.up))
        guard (1...VestProtocol.maxDuration).contains(seconds) else { throw VestLinkError.invalid("Unsupported recording duration.") }
        let session = UUID(), command = UUID()
        sessionID = session; buffer = nil; failure = nil; receivedSamples = 0; telemetrySamples = []; startedOnPhone = nil; finishedOnPhone = nil; finishedContact = nil
        liveDuration = nil; recordingFinished = false
        expectedStart = (command, seconds)
        awaitedCommands.insert(command)
        try await peer.send(VestMessage(kind: .start, commandID: command, sessionID: session, durationSeconds: seconds))
        let reply = try await waitForReply(command)
        guard reply.kind == .started, reply.sessionID == session, let metadata = reply.metadata,
              metadata.durationSeconds == seconds else { throw VestLinkError.invalid("Simulator did not acknowledge the recording.") }
        // The phone's timestamp determines History; remote clock skew cannot move the saved entry.
        guard buffer != nil else { throw VestLinkError.invalid("Missing recording metadata.") }
    }

    func restartRecording(duration: Duration) async throws { try await startRecording(duration: duration) }

    func cancelRecording() async {
        guard let session = sessionID, let peer = transport else { return }
        if buffer?.isFinished == true { sessionID = nil; buffer = nil; return }
        sessionID = nil; buffer = nil; receivedSamples = 0
        let command = UUID()
        awaitedCommands.insert(command)
        do {
            try await peer.send(VestMessage(kind: .cancel, commandID: command, sessionID: session))
            let reply = try await waitForReply(command, timeout: .seconds(3))
            guard reply.kind == .cancelled else { throw VestLinkError.invalid("Simulator did not confirm cancellation.") }
        } catch { disconnect() } // A new connection never resumes an unacknowledged attempt.
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let failure { throw failure }
            if let buffer, buffer.isFinished, let start = startedOnPhone {
                return ECGRecording(id: buffer.sessionID, device: .vest,
                    deviceModel: "\(peerName) · \(buffer.metadata.generatorVersion) · protocol \(VestProtocol.version)", startDate: start,
                    channels: buffer.metadata.leads.enumerated().compactMap { index, lead in
                        ECGLead(rawValue: lead).map { ECGChannel(lead: $0, waveform: Waveform(samples: buffer.channel(index), sampleRate: Double(buffer.metadata.sampleRate))) }
                    }, electrodeContact: finishedContact, origin: .simulated,
                    acquisition: ECGAcquisition(protocolVersion: VestProtocol.version, generatorVersion: buffer.metadata.generatorVersion,
                        unit: buffer.metadata.unit, remoteStartedAt: buffer.metadata.startedAt, receivedAt: finishedOnPhone ?? start, telemetry: telemetrySamples))
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw VestLinkError.timedOut("The simulator did not confirm a complete recording. Keep both apps open and try again.")
    }

    func statusUpdates() -> AsyncStream<DeviceStatus> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(32)) { continuation in
            observers[id] = continuation
            continuation.yield(latest)
            continuation.onTermination = { [weak self] _ in Task { @MainActor [weak self] in self?.observers[id] = nil } }
        }
    }

    private func receive(_ message: VestMessage) {
        lastMessageAt = ContinuousClock.now
        if let command = message.commandID, awaitedCommands.contains(command) { pending[command] = message }
        if message.kind == .error {
            if message.commandID == nil { fail(message.detail ?? "Simulator error") }
            return
        }
        do {
            switch message.kind {
            case .started:
                guard let expectedStart, message.commandID == expectedStart.command, message.sessionID == sessionID,
                      let sessionID, let metadata = message.metadata, metadata.durationSeconds == expectedStart.seconds else { return }
                guard buffer == nil else { return } // Duplicate acknowledgement is idempotent.
                buffer = try VestRecordingBuffer(sessionID: sessionID, metadata: metadata)
                startedOnPhone = Date()
                liveDuration = metadata.durationSeconds
            case .revised:
                guard message.sessionID == sessionID, let seconds = message.durationSeconds, var recording = buffer else { return }
                try recording.revise(durationSeconds: seconds)
                buffer = recording
                liveDuration = recording.metadata.durationSeconds
            case .status:
                guard let telemetry = message.telemetry, telemetry.valid else { throw VestLinkError.invalid("Invalid simulator telemetry.") }
                update(telemetry)
            case .samples:
                guard message.sessionID == sessionID else { return }
                guard buffer != nil else { throw VestLinkError.invalid("ECG data arrived before the start acknowledgement.") }
                try buffer?.append(message)
                receivedSamples = buffer?.sampleCount ?? 0
            case .finished:
                guard message.sessionID == sessionID else { return }
                guard buffer != nil else { throw VestLinkError.invalid("Recording finished without a start acknowledgement.") }
                try buffer?.finish(message)
                finishedOnPhone = Date()
                finishedContact = latest.electrodeContact
                recordingFinished = true
                if let peer = transport {
                    Task { try? await peer.send(VestMessage(kind: .received, sessionID: message.sessionID)) }
                }
            default: break
            }
        } catch { fail(error.localizedDescription) }
    }

    private func waitForReply(_ id: UUID, timeout: Duration = .seconds(8)) async throws -> VestMessage {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        defer { pending[id] = nil; awaitedCommands.remove(id) }
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let reply = pending.removeValue(forKey: id) {
                if reply.kind == .error { throw VestLinkError.invalid(reply.detail ?? "Simulator command rejected") }
                return reply
            }
            if let failure { throw failure }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw VestLinkError.timedOut("Simulator did not respond. Check that both phones are on the same Wi-Fi and both apps are open.")
    }

    private func update(_ telemetry: VestTelemetry) {
        battery = telemetry.battery
        if let startedOnPhone, buffer != nil, buffer?.isFinished == false, telemetrySamples.count < 1500 {
            telemetrySamples.append(ECGTelemetrySample(secondsFromStart: max(0, Date().timeIntervalSince(startedOnPhone)),
                connected: telemetry.connected, contacts: telemetry.contacts, heartbeat: telemetry.heartbeat,
                moving: telemetry.moving, battery: telemetry.battery, recording: telemetry.recording))
        }
        let contacts = Dictionary(uniqueKeysWithValues: telemetry.contacts.compactMap { key, value in Electrode(rawValue: key).map { ($0, value) } })
        publish(DeviceStatus(isConnected: telemetry.connected, electrodeContact: contacts, heartbeatDetected: telemetry.heartbeat,
                             isRecording: telemetry.recording, movementDetected: telemetry.moving))
    }
    private func publish(_ status: DeviceStatus) {
        latest = status
        for observer in observers.values { observer.yield(status) }
    }
    private func fail(_ reason: String) {
        failure = .invalid(reason); buffer = nil
        isPaired = false
        watchdog?.cancel(); watchdog = nil
        let old = transport; transport = nil
        old?.onClose = nil; old?.close(reason: reason)
        connectionMessage = reason
        publish(DeviceStatus())
    }
    private func startWatchdog() {
        lastMessageAt = ContinuousClock.now
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                if self.lastMessageAt.duration(to: ContinuousClock.now) > .seconds(8) {
                    self.transport?.close(reason: "Simulator stopped responding. Keep both apps in the foreground and reconnect.")
                    return
                }
            }
        }
    }
}
