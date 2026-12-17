import Foundation
import Network
import Testing
@testable import ECG

struct VestProtocolTests {
    @Test func checksumMatchesIndependentFloat32LittleEndianFixture() {
        #expect(VestProtocol.digest([1, 0, -1]) == "b3f8ff72f9cffd28c8e920dee27829b9e5f34dfffa3c46603f59f85747e595ec")
    }

    @Test func wireUsesBigEndianLengthAndUnixMilliseconds() throws {
        let metadata = VestMetadata(startedAt: Date(timeIntervalSince1970: 1234), durationSeconds: 1)
        let data = try VestFrameDecoder.encode(VestMessage(kind: .started, metadata: metadata))
        #expect(data.prefix(4).reduce(0) { $0 * 256 + Int($1) } == data.count - 4)
        let json = try #require(try JSONSerialization.jsonObject(with: data.dropFirst(4)) as? [String: Any])
        let fields = try #require(json["metadata"] as? [String: Any])
        #expect(fields["startedAt"] as? Double == 1234000)
    }

    @Test func framingAcceptsSplitAndCoalescedMessages() throws {
        let first = VestMessage(kind: .pair, commandID: UUID(), code: "123456")
        let second = VestMessage(kind: .status, telemetry: VestTelemetry())
        let bytes = try VestFrameDecoder.encode(first) + VestFrameDecoder.encode(second)
        var decoder = VestFrameDecoder()
        var decoded: [VestMessage] = []
        for byte in bytes { decoded += try decoder.append(Data([byte])) }
        #expect(decoded == [first, second])
        var combined = VestFrameDecoder()
        #expect(try combined.append(bytes) == [first, second])
    }

    @Test func rejectsOversizedAndUnsupportedFrames() throws {
        var decoder = VestFrameDecoder()
        #expect(throws: (any Error).self) { try decoder.append(Data([0x7f, 0xff, 0xff, 0xff])) }
        var other = VestFrameDecoder()
        var wrong = VestMessage(kind: .status); wrong.version = 2
        #expect(throws: (any Error).self) { try other.append(VestFrameDecoder.encode(wrong)) }
    }

    @Test func onlyCompleteMatchingRecordingCanFinish() throws {
        let id = UUID(), samples = VestSimulationSettings().samples(offset: 0, count: 250)
        var buffer = try VestRecordingBuffer(sessionID: id, metadata: VestMetadata(durationSeconds: 1))
        try buffer.append(VestMessage(kind: .samples, sessionID: UUID(), sequence: 0, offset: 0, samples: samples))
        #expect(buffer.sampleCount == 0)
        try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 0, offset: 0, samples: samples))
        #expect(!buffer.isFinished)
        #expect(throws: (any Error).self) { try buffer.finish(VestMessage(kind: .finished, sessionID: id, sequence: 1, totalSamples: 250, digest: "wrong")) }
        try buffer.finish(VestMessage(kind: .finished, sessionID: id, sequence: 1, totalSamples: 250, digest: VestProtocol.digest(samples)))
        #expect(buffer.isFinished)
        #expect(buffer.channel(1) == stride(from: 1, to: samples.count, by: 3).map { samples[$0] })
    }

    @Test func rejectsMissingDuplicateNonfiniteAndOversizeSamples() throws {
        let id = UUID(), values = VestSimulationSettings().samples(offset: 0, count: 250)
        var buffer = try VestRecordingBuffer(sessionID: id, metadata: VestMetadata(durationSeconds: 2))
        #expect(throws: (any Error).self) { try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 1, offset: 0, samples: values)) }
        #expect(throws: (any Error).self) { try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 0, offset: 0, samples: [.nan, 0, 0])) }
        #expect(throws: (any Error).self) { try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 0, offset: 0, samples: [101, 0, 0])) }
        #expect(throws: (any Error).self) { try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 0, offset: 0, samples: values + values)) }
        try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 0, offset: 0, samples: values))
        #expect(throws: (any Error).self) { try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 0, offset: 0, samples: values)) }
        #expect(throws: (any Error).self) { try buffer.finish(VestMessage(kind: .finished, sessionID: id, sequence: 1, totalSamples: 250, digest: VestProtocol.digest(values))) }
    }

    @Test func rejectsUnsupportedSignalContract() throws {
        for metadata in [VestMetadata(sampleRate: 500, durationSeconds: 1), VestMetadata(leads: ["II"], durationSeconds: 1),
                         VestMetadata(unit: "V", durationSeconds: 1), VestMetadata(durationSeconds: 0),
                         VestMetadata(durationSeconds: 601), VestMetadata(durationSeconds: 1, origin: "device")] {
            #expect(throws: (any Error).self) { try VestRecordingBuffer(sessionID: UUID(), metadata: metadata) }
        }
    }

    @Test func generatorChangesWithScenarioAndRetainsExactShape() {
        var settings = VestSimulationSettings()
        let normal = settings.samples(offset: 0, count: 250)
        settings.heartRate = 150
        #expect(settings.samples(offset: 0, count: 250) != normal)
        settings.telemetry.heartbeat = false
        #expect(settings.samples(offset: 0, count: 250) == Array(repeating: Float(0), count: 750))
        settings.telemetry.heartbeat = true
        settings.telemetry.contacts["ra"] = false
        let loose = settings.samples(offset: 0, count: 250)
        #expect(stride(from: 0, to: loose.count, by: 3).allSatisfy { loose[$0] == 0 })
        #expect(stride(from: 1, to: loose.count, by: 3).contains { $0 != 0 })
        #expect(normal.count == 750 && normal.allSatisfy(\.isFinite))
    }

    @Test func revisionExtendsTheSameRecordingAndRejectsAShorterLength() throws {
        let id = UUID()
        let first = VestSimulationSettings().samples(offset: 0, count: 250)
        var buffer = try VestRecordingBuffer(sessionID: id, metadata: VestMetadata(durationSeconds: 1))
        try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 0, offset: 0, samples: first))
        try buffer.revise(durationSeconds: 2)
        #expect(buffer.expectedCount == 500)
        let second = VestSimulationSettings().samples(offset: 250, count: 250)
        try buffer.append(VestMessage(kind: .samples, sessionID: id, sequence: 1, offset: 250, samples: second))
        #expect(throws: (any Error).self) { try buffer.revise(durationSeconds: 1) }
        let all = first + second
        try buffer.finish(VestMessage(kind: .finished, sessionID: id, sequence: 2, totalSamples: 500, digest: VestProtocol.digest(all)))
        #expect(buffer.isFinished)
    }
}

@MainActor @Suite(.serialized)
struct VestNetworkTests {
    private func waitUntil(_ condition: () -> Bool) async throws {
        let end = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition() && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(25)) }
        #expect(condition())
    }
    private func connect(_ source: ExternalVestSource, _ server: VestSimulatorServer, code: String = "123456") async throws {
        try server.start(code: "123456")
        try await waitUntil { server.port != nil }
        let port = try #require(server.port)
        try await source.connect(to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!), code: code)
    }

    @Test func scriptedOutcomeIsPinnedAcrossTCPAndNewSessions() async throws {
        let server = VestSimulatorServer(), source = ExternalVestSource()
        defer { source.disconnect(); server.stop() }
        try await connect(source, server)
        for outcome in VestDemoOutcome.allCases {
            server.demoOutcome = outcome
            try await source.startRecording(duration: .seconds(1))
            server.demoOutcome = .changed
            let signal = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(4)))
            #expect(source.captureDemoOutcome == outcome)
            let store = DemoStore(start: .firstVisit)
            try store.enableSimulatorDemo()
            let flow = RecordingFlow(); flow.source = source
            flow.finish(with: PendingResult(recording: signal,
                analysis: .init(status: .notAnalyzed, heartRate: 0, reasons: []), analyzerVersion: "capture-only"), store: store)
            let entry = try #require(store.recordings.first)
            #expect(entry.status == DemoResultChoice(simulator: outcome).scriptedStatus)
            #expect(store.analyses(for: entry.id).first?.output?.comparison == DemoResultChoice(simulator: outcome).comparison)
        }
    }

    @Test func recordsAcrossTCPAndPersistsAsUnanalysedTestData() async throws {
        let server = VestSimulatorServer(), source = ExternalVestSource()
        defer { source.disconnect(); server.stop() }
        try await connect(source, server)
        #expect(source.isPaired && server.isPaired)
        try await source.startRecording(duration: .seconds(2))
        let recording = try #require(try await source.nextRecording(after: .distantFuture, timeout: .seconds(6)))
        #expect(recording.origin == .simulated)
        #expect(recording.channels.map { $0.waveform.samples.count } == [500, 500, 500])
        #expect(recording.duration == 2)
        server.settings.telemetry.contacts["la"] = false
        server.settings.telemetry.battery = 12
        try await waitUntil { source.battery == 12 }
        #expect(try await source.nextRecording(after: .distantPast, timeout: .seconds(1)) == recording)
        #expect(recording.acquisition?.unit == "mV")
        #expect(recording.acquisition?.telemetry.isEmpty == false)
        let encoded = try ECGSignalCoder.encode(recording)
        #expect(try ECGSignalCoder.decode(encoded) == recording)
        try await waitUntil { server.lastEvent.contains("verified") }
        let directory = URL.temporaryDirectory.appending(path: "VestStorage-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "ECG.store")
        let store = DemoStore(start: nil, database: try .onDisk(at: url), pinStore: InMemoryPINStore())
        let flow = RecordingFlow(); flow.source = source
        let outcome = await FinishedRecordingCheck.run(flow: flow, store: store)
        guard case .passed(let result) = outcome else { Issue.record("Expected capture-only success"); return }
        flow.finish(with: result, store: store)
        let entry = try #require(store.recordings.first)
        #expect(entry.status == .notAnalyzed && entry.origin == .simulated)
        #expect(store.recording(for: entry.id)?.channels == recording.channels)
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url), pinStore: InMemoryPINStore())
        #expect(reopened.recording(for: entry.id)?.acquisition?.telemetry == recording.acquisition?.telemetry)
        #expect(reopened.recording(for: entry.id)?.channels == recording.channels)
    }

    @Test func rejectsWrongPairingCodeAndRecoversWithNewConnection() async throws {
        let server = VestSimulatorServer(), source = ExternalVestSource()
        defer { source.disconnect(); server.stop() }
        await #expect(throws: (any Error).self) { try await connect(source, server, code: "000000") }
        #expect(!source.isPaired)
        try await waitUntil { !server.isPaired }
        try await Task.sleep(for: .milliseconds(100))
        try await connect(source, server)
        #expect(source.isPaired)
    }

    @Test func cancelsAndRestartsWithIndependentSessionID() async throws {
        let server = VestSimulatorServer(), source = ExternalVestSource()
        defer { source.disconnect(); server.stop() }
        try await connect(source, server)
        try await source.startRecording(duration: .seconds(5))
        await source.cancelRecording()
        #expect(!server.isRecording && source.receivedSamples == 0)
        try await source.startRecording(duration: .seconds(1))
        let first = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(4)))
        try await source.restartRecording(duration: .seconds(1))
        let second = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(4)))
        #expect(first.id != second.id)
        #expect(second.channels[0].waveform.samples.count == 250)
    }

    @Test func electrodeFaultStaysInTheSameRecording() async throws {
        let server = VestSimulatorServer(), source = ExternalVestSource()
        defer { source.disconnect(); server.stop() }
        try await connect(source, server)
        try await source.startRecording(duration: .seconds(1))
        server.settings.telemetry.contacts["ra"] = false
        #expect(server.isRecording)
        var iterator = source.statusUpdates().makeAsyncIterator()
        var sawLoose = false
        for _ in 0..<6 {
            if await iterator.next()?.electrodeContact?[.ra] == false { sawLoose = true; break }
        }
        #expect(sawLoose)
        let recording = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(5)))
        #expect(recording.duration == 1)
        let leadI = try #require(recording.channel(.i)?.waveform.samples)
        let leadII = try #require(recording.channel(.ii)?.waveform.samples)
        #expect(leadI.allSatisfy { $0 == 0 })
        #expect(leadII.contains { $0 != 0 })
    }

    @Test func lengthRevisionKeepsOneRecording() async throws {
        let server = VestSimulatorServer(), source = ExternalVestSource()
        defer { source.disconnect(); server.stop() }
        try await connect(source, server)
        try await source.startRecording(duration: .seconds(1))
        server.reviseDuration(2)
        let longer = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(6)))
        #expect(longer.duration == 2)
        #expect(longer.channels.map { $0.waveform.samples.count } == [500, 500, 500])

        try await source.startRecording(duration: .seconds(3))
        server.reviseDuration(1)
        let shorter = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(6)))
        #expect(shorter.duration == 1)
        #expect(shorter.id != longer.id)
        #expect(shorter.channels[0].waveform.samples.count == 250)
    }

    @Test func manualDisconnectFailsCurrentAttemptAndCanPairAgain() async throws {
        let server = VestSimulatorServer(), source = ExternalVestSource()
        defer { source.disconnect(); server.stop() }
        try await connect(source, server)
        try await source.startRecording(duration: .seconds(5))
        source.disconnect()
        #expect(source.sessionFailure != nil)
        await #expect(throws: (any Error).self) { try await source.nextRecording(after: .distantPast, timeout: .seconds(1)) }
        try await Task.sleep(for: .milliseconds(100))
        try await connect(source, server)
        try await source.startRecording(duration: .seconds(1))
        let recording = try await source.nextRecording(after: .distantPast, timeout: .seconds(4))
        #expect(recording?.duration == 1)
    }

    @Test func commandRetriesAreIdempotentAndRejectChangedContent() async throws {
        let server = VestSimulatorServer()
        defer { server.stop() }
        try server.start(code: "123456")
        try await waitUntil { server.port != nil }
        let port = try #require(server.port)
        let transport = VestTransport(NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp))
        defer { transport.close() }
        var ready = false
        var messages: [VestMessage] = []
        transport.onReady = { ready = true }
        transport.onMessage = { messages.append($0) }
        transport.start()
        try await waitUntil { ready }
        try await transport.send(VestMessage(kind: .pair, commandID: UUID(), code: "123456"))
        try await waitUntil { messages.contains { $0.kind == .paired } }
        let id = UUID(), session = UUID()
        let start = VestMessage(kind: .start, commandID: id, sessionID: session, durationSeconds: 2)
        try await transport.send(start)
        try await waitUntil { messages.contains { $0.kind == .started } }
        try await Task.sleep(for: .milliseconds(1200))
        try await transport.send(start)
        try await waitUntil { messages.filter { $0.kind == .started }.count == 2 }
        #expect(server.sentSamples >= 250)
        let acknowledgements = messages.filter { $0.kind == .started }
        #expect(acknowledgements[0] == acknowledgements[1])
        var changed = start; changed.durationSeconds = 3
        try await transport.send(changed)
        try await waitUntil { messages.contains { $0.kind == .error } }
        #expect(server.duration == 2)
    }

    @Test(arguments: ["packet", "digest", "finish", "disconnect"])
    func neverReturnsAnIncompleteRecording(fault: String) async throws {
        let server = VestSimulatorServer(), source = ExternalVestSource()
        defer { source.disconnect(); server.stop() }
        server.omitPacketForTesting = fault == "packet"
        server.corruptDigestForTesting = fault == "digest"
        server.suppressFinishForTesting = fault == "finish"
        try await connect(source, server)
        try await source.startRecording(duration: .seconds(1))
        if fault == "disconnect" { server.disconnect() }
        await #expect(throws: (any Error).self) { try await source.nextRecording(after: .distantPast, timeout: .seconds(3)) }
    }
}
