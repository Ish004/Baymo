import Foundation
import Network
import Observation

@MainActor @Observable
final class VestSimulatorServer {
    var demoOutcome: VestDemoOutcome = .savedOnly
    var settings = VestSimulationSettings() { didSet { settingsChanged() } }
    private(set) var code = String(format: "%06d", Int.random(in: 0...999999))
    private(set) var port: UInt16?
    private(set) var isRunning = false
    private(set) var isPaired = false
    private(set) var isRecording = false
    private(set) var sentSamples = 0
    private(set) var duration = 0
    /// Length shown before Baymo starts an attempt. A live recording uses `duration`.
    var plannedDuration = 30
    private(set) var lastEvent = "Start the simulator to connect Baymo."
    private(set) var events: [String] = []
    private(set) var preview: [Float] = []
    /// When set, the Wi-Fi link loops this vest export instead of the synthetic generator.
    var playbackStrip: VestStrip?
    var name = "Vest Simulator"
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var transport: VestTransport?
    @ObservationIgnored private var recordingTask: Task<Void, Never>?
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var commandTask: Task<Void, Never>?
    @ObservationIgnored private var activeSession: UUID?
    @ObservationIgnored private var commands: [UUID: (VestMessage, VestMessage)] = [:]
    @ObservationIgnored private var commandOrder: [UUID] = []
    @ObservationIgnored private var pairingFailures = 0
    @ObservationIgnored var omitPacketForTesting = false
    @ObservationIgnored var corruptDigestForTesting = false
    @ObservationIgnored var suppressFinishForTesting = false

    var telemetry: VestTelemetry {
        var value = settings.telemetry
        value.recording = isRecording
        value.connected = value.connected && value.battery > 0
        return value
    }

    func start(port requestedPort: UInt16 = 0, code testCode: String? = nil) throws {
        guard listener == nil else { return }
        code = testCode ?? String(format: "%06d", Int.random(in: 0...999999))
        pairingFailures = 0
        let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: requestedPort)!)
        self.listener = listener
        listener.service = NWListener.Service(name: name, type: VestProtocol.serviceType)
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor [weak self, weak listener] in
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready: self.isRunning = true; self.port = listener.port?.rawValue; self.log("Ready to pair")
                case .failed(let error): self.stop(); self.log(error.localizedDescription)
                case .waiting(let error): self.stop(); self.log("Allow Local Network access in Settings, then start again. \(error.localizedDescription)")
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor [weak self] in self?.accept(connection) }
        }
        listener.start(queue: .main)
    }

    func stop() {
        listener?.cancel(); listener = nil
        disconnect()
        isRunning = false; port = nil
        log("Simulator stopped")
    }

    /// Changes the length of the current attempt, never below samples already sent.
    /// Before a recording, this only updates the length shown on the simulator.
    func reviseDuration(_ seconds: Int) {
        let requested = min(VestProtocol.maxDuration, max(1, seconds))
        guard isRecording else {
            plannedDuration = requested
            return
        }
        let sentSeconds = (sentSamples + VestProtocol.sampleRate - 1) / VestProtocol.sampleRate
        duration = min(VestProtocol.maxDuration, max(sentSeconds, requested))
    }

    func disconnect() {
        recordingTask?.cancel(); heartbeatTask?.cancel(); commandTask?.cancel()
        recordingTask = nil; heartbeatTask = nil; commandTask = nil
        let old = transport
        transport = nil
        old?.onClose = nil; old?.close()
        isPaired = false; isRecording = false; activeSession = nil
        commands = [:]; commandOrder = []
        log("Disconnected · unfinished recording discarded")
    }

    private func accept(_ connection: NWConnection) {
        guard transport == nil, pairingFailures < 5 else { connection.cancel(); return }
        let peer = VestTransport(connection)
        transport = peer
        peer.onClose = { [weak self, weak peer] reason in
            guard let self, self.transport === peer else { return }
            self.disconnect(); self.log(reason)
        }
        peer.onMessage = { [weak self, weak peer] message in
            guard let self, let peer, self.transport === peer else { return }
            let previous = self.commandTask
            self.commandTask = Task { [weak self] in
                await previous?.value
                guard !Task.isCancelled else { return }
                await self?.handle(message, peer: peer)
            }
        }
        peer.start()
        heartbeatTask = Task { [weak self, weak peer] in
            var seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, let peer, self.transport === peer else { return }
                seconds += 1
                if !self.isPaired && seconds >= 10 { peer.close(reason: "Pairing timed out"); return }
                if self.isPaired {
                    do { try await peer.send(VestMessage(kind: .status, telemetry: self.telemetry)) }
                    catch { peer.close(reason: error.localizedDescription); return }
                }
            }
        }
    }

    private func handle(_ message: VestMessage, peer: VestTransport) async {
        guard transport === peer, !Task.isCancelled else { return }
        do {
            if message.kind == .pair {
                guard !isPaired, message.code == code else {
                    pairingFailures += 1
                    try await peer.send(VestMessage(kind: .error, commandID: message.commandID, detail: "Pairing code is incorrect. Check the simulator screen."))
                    peer.close(reason: "Pairing rejected")
                    if pairingFailures >= 5 { log("Too many pairing attempts. Stop and start the simulator to try again.") }
                    return
                }
                isPaired = true
                try await peer.send(VestMessage(kind: .paired, commandID: message.commandID, name: name, telemetry: telemetry))
                log("Baymo connected")
                return
            }
            guard isPaired else { peer.close(reason: "Pair first"); return }
            if message.kind == .received, message.sessionID == activeSession {
                log("Baymo received and verified the complete ECG")
                return
            }
            guard let commandID = message.commandID else { throw VestLinkError.invalid("Missing command ID") }
            if let (original, reply) = commands[commandID] {
                guard original == message else { throw VestLinkError.invalid("Command ID reused with different content") }
                try await peer.send(reply)
                return
            }
            let reply: VestMessage
            switch message.kind {
            case .start:
                guard let session = message.sessionID, let seconds = message.durationSeconds,
                      (1...VestProtocol.maxDuration).contains(seconds), telemetry.ready else {
                    throw VestLinkError.invalid("Simulator is not ready. Check connection, battery, heartbeat and electrodes.")
                }
                recordingTask?.cancel()
                activeSession = session; isRecording = true; sentSamples = 0; duration = seconds
                var metadata = VestMetadata(durationSeconds: seconds)
                metadata.demoOutcome = demoOutcome
                if let playbackStrip { metadata.generatorVersion = "vest-export-\(playbackStrip.id)" }
                reply = VestMessage(kind: .started, commandID: commandID, sessionID: session, metadata: metadata)
                try await peer.send(reply)
                guard transport === peer, !Task.isCancelled else { return }
                recordingTask = Task { [weak self] in await self?.record(session: session, metadata: metadata, peer: peer) }
                log("Recording \(seconds) seconds")
            case .cancel:
                guard message.sessionID == activeSession else {
                    throw VestLinkError.invalid("Cancel does not match the active recording")
                }
                recordingTask?.cancel(); recordingTask = nil; isRecording = false; activeSession = nil
                reply = VestMessage(kind: .cancelled, commandID: commandID, sessionID: message.sessionID)
                try await peer.send(reply)
                log("Recording cancelled by Baymo")
            default: throw VestLinkError.invalid("Unexpected simulator command")
            }
            guard transport === peer, !Task.isCancelled else { return }
            commandOrder.append(commandID)
            commands[commandID] = (message, reply)
            if commandOrder.count > 32 { commands[commandOrder.removeFirst()] = nil }
        } catch {
            try? await peer.send(VestMessage(kind: .error, commandID: message.commandID, sessionID: message.sessionID, detail: error.localizedDescription))
            log(error.localizedDescription)
        }
    }

    private func record(session: UUID, metadata: VestMetadata, peer: VestTransport) async {
        var all: [Float] = []
        var sequence = 0
        var announced = metadata.durationSeconds
        do {
            while true {
                if try await closeIfComplete(session: session, peer: peer, announced: &announced) { break }
                try await Task.sleep(for: .seconds(1))
                try Task.checkCancellation()
                guard activeSession == session, transport === peer else { return }
                if try await closeIfComplete(session: session, peer: peer, announced: &announced) { break }
                try await announceDuration(session: session, peer: peer, announced: &announced)
                let count = metadata.sampleRate
                let values = packetSamples(offset: sentSamples, count: count)
                preview = stride(from: 1, to: values.count, by: 3).map { values[$0] }
                let message = VestMessage(kind: .samples, sessionID: session, sequence: sequence, offset: sentSamples, samples: values)
                if !(omitPacketForTesting && sequence == 0) { try await peer.send(message) }
                all.append(contentsOf: values)
                sentSamples += count
                sequence += 1
            }
            try Task.checkCancellation()
            guard activeSession == session, transport === peer else { return }
            isRecording = false
            if !suppressFinishForTesting {
                try await peer.send(VestMessage(kind: .finished, sessionID: session, sequence: sequence,
                                               totalSamples: sentSamples, digest: corruptDigestForTesting ? "bad" : VestProtocol.digest(all)))
            }
            log("Signal sent · waiting for Baymo to verify")
        } catch is CancellationError { /* An interrupted attempt is never completed. */ }
        catch { peer.close(reason: error.localizedDescription) }
    }

    /// True when every sample for the current length has been sent. Announces a new length first.
    private func closeIfComplete(session: UUID, peer: VestTransport, announced: inout Int) async throws -> Bool {
        guard sentSamples >= duration * VestProtocol.sampleRate else { return false }
        try await announceDuration(session: session, peer: peer, announced: &announced)
        return true
    }

    private func announceDuration(session: UUID, peer: VestTransport, announced: inout Int) async throws {
        guard activeSession == session, duration != announced else { return }
        try await peer.send(VestMessage(kind: .revised, sessionID: session, durationSeconds: duration))
        announced = duration
        log("Length revised to \(duration) seconds")
    }

    private func packetSamples(offset: Int, count: Int) -> [Float] {
        guard let playbackStrip else { return settings.samples(offset: offset, count: count) }
        var output: [Float] = []
        output.reserveCapacity(count * VestProtocol.leads.count)
        for index in offset ..< (offset + count) {
            for lead in VestProtocol.leads {
                output.append(playbackStrip.value(lead: lead, outputFrame: index, outputRate: Double(VestProtocol.sampleRate)))
            }
        }
        return settings.applyingFaults(to: output)
    }

    private func settingsChanged() {
        guard isPaired, let peer = transport else { return }
        let update = VestMessage(kind: .status, telemetry: telemetry)
        Task { try? await peer.send(update) }
    }

    private func log(_ message: String) {
        lastEvent = message
        events.insert("\(Date().formatted(date: .omitted, time: .standard)) · \(message)", at: 0)
        if events.count > 30 { events.removeLast() }
    }
}
