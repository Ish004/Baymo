import Foundation

nonisolated enum VestBLEScenarioApplier {
    struct Applied: Sendable {
        var send: Bool
        var flags: UInt8
        var leadOffMask: UInt8
        var samples: [Int16]
        var corruptCRC: Bool
    }

    static func apply(frames: [[Int16]], scenario: VestBLEScenario, sequence: UInt16) -> Applied {
        let channelCount = Int(VestBLE.channelCount)
        var samples = frames.flatMap { frame -> [Int16] in
            precondition(frame.count == channelCount)
            return frame
        }
        switch scenario {
        case .clean, .disconnect:
            return Applied(send: true, flags: 0, leadOffMask: 0, samples: samples, corruptCRC: false)
        case .packetLoss:
            return Applied(send: sequence % 10 != 9, flags: 0, leadOffMask: 0, samples: samples, corruptCRC: false)
        case .flatline(let lead, let allChannels):
            for frameIndex in 0 ..< frames.count {
                let base = frameIndex * channelCount
                if allChannels {
                    for channel in 0 ..< channelCount { samples[base + channel] = 0 }
                } else {
                    samples[base + lead.rawValue] = 0
                }
            }
            return Applied(send: true, flags: VestBLE.Flag.flatline, leadOffMask: 0, samples: samples, corruptCRC: false)
        case .noise(let lead):
            let offset = noiseOffset(for: sequence)
            for frameIndex in 0 ..< frames.count {
                let index = frameIndex * channelCount + lead.rawValue
                samples[index] = Int16(clamping: Int32(samples[index]) + Int32(offset))
            }
            return Applied(send: true, flags: VestBLE.Flag.noise, leadOffMask: 0, samples: samples, corruptCRC: false)
        case .leadOff(let lead):
            for frameIndex in 0 ..< frames.count {
                samples[frameIndex * channelCount + lead.rawValue] = 0
            }
            return Applied(send: true, flags: 0, leadOffMask: lead.maskBit, samples: samples, corruptCRC: false)
        case .badCRC:
            return Applied(send: true, flags: 0, leadOffMask: 0, samples: samples, corruptCRC: true)
        }
    }

    static func noiseOffset(for sequence: UInt16) -> Int16 {
        Int16(Int((UInt32(sequence) &* 1_103_515_245) % 4001) - 2000)
    }

    static func encodePacket(frames: [[Int16]], scenario: VestBLEScenario, sequence: UInt16) -> Data? {
        let applied = apply(frames: frames, scenario: scenario, sequence: sequence)
        guard applied.send else { return nil }
        var packet = VestBLEPacket.encodeWaveform(
            flags: applied.flags,
            sequence: sequence,
            leadOffMask: applied.leadOffMask,
            samples: applied.samples
        )
        if applied.corruptCRC {
            var bytes = [UInt8](packet)
            bytes[bytes.count - 2] ^= 0x01
            packet = Data(bytes)
        }
        return packet
    }
}

/// One looping strip of five Int16 microvolt channels.
nonisolated struct VestBLEFixture: Sendable {
    var id: String
    var frameCount: Int
    var samples: [Int16]

    init(id: String, frameCount: Int, samples: [Int16]) {
        precondition(samples.count == frameCount * Int(VestBLE.channelCount))
        self.id = id
        self.frameCount = frameCount
        self.samples = samples
    }

    func frame(at index: Int) -> [Int16] {
        let wrapped = ((index % frameCount) + frameCount) % frameCount
        let start = wrapped * Int(VestBLE.channelCount)
        return Array(samples[start ..< start + Int(VestBLE.channelCount)])
    }
}

nonisolated struct VestBLECursor: Sendable {
    var fixture: VestBLEFixture
    private(set) var sessionId: UInt32 = 0
    private(set) var sequence: UInt16 = 0
    private(set) var frameIndex: Int = 0
    private(set) var durationSeconds: UInt16 = 30
    private(set) var startedAt: ContinuousClock.Instant?
    private(set) var isActive = false

    init(fixture: VestBLEFixture) {
        self.fixture = fixture
    }

    mutating func start(durationSeconds: UInt16, now: ContinuousClock.Instant = ContinuousClock.now) -> Bool {
        guard VestBLE.accepts(duration: durationSeconds) else { return false }
        sessionId = UInt32.random(in: 1 ... UInt32.max)
        sequence = 0
        frameIndex = 0
        self.durationSeconds = durationSeconds
        startedAt = now
        isActive = true
        return true
    }

    mutating func stop() {
        isActive = false
    }

    /// Whole seconds already elapsed, rounded up so a revision never drops samples already sent.
    func minimumDuration(now: ContinuousClock.Instant = .now) -> UInt16 {
        guard isActive, let startedAt else { return VestBLE.minimumDuration }
        let elapsed = startedAt.duration(to: now)
        let extra: Int64 = elapsed.components.attoseconds > 0 ? 1 : 0
        let value = max(Int64(VestBLE.minimumDuration), elapsed.components.seconds + extra)
        return UInt16(min(Int64(VestBLE.maximumDuration), value))
    }

    /// Keeps the same session. A shorter value than the elapsed time is refused.
    @discardableResult
    mutating func revise(durationSeconds: UInt16, now: ContinuousClock.Instant = .now) -> Bool {
        guard isActive, VestBLE.accepts(duration: durationSeconds), durationSeconds >= minimumDuration(now: now) else { return false }
        self.durationSeconds = durationSeconds
        return true
    }

    func hasExpired(now: ContinuousClock.Instant) -> Bool {
        guard let startedAt else { return false }
        return startedAt.duration(to: now) >= .seconds(Int(durationSeconds))
    }

    /// Nil when the scenario drops the packet. The sequence still advances.
    mutating func nextWaveform(
        frameCount: UInt8 = VestBLE.defaultFramesPerPacket,
        scenario: VestBLEScenario,
        now: ContinuousClock.Instant = ContinuousClock.now
    ) -> Data? {
        guard isActive, frameCount >= 1, frameCount <= VestBLE.maxFramesPerPacket else { return nil }
        if hasExpired(now: now) {
            isActive = false
            return nil
        }
        var frames: [[Int16]] = []
        for _ in 0 ..< Int(frameCount) {
            frames.append(fixture.frame(at: frameIndex))
            frameIndex += 1
        }
        let current = sequence
        sequence &+= 1
        return VestBLEScenarioApplier.encodePacket(frames: frames, scenario: scenario, sequence: current)
    }
}

nonisolated struct VestBLEAssembler: Sendable {
    private(set) var sessionId: UInt32?
    private(set) var expected: UInt16 = 0
    private(set) var packetsOk: Int = 0
    private(set) var gaps: Int = 0
    private(set) var crcErrors: Int = 0
    private(set) var flatline = false
    private(set) var noiseFlag = false
    private(set) var lastLeadOffMask: UInt8 = 0
    private(set) var consecutiveZeroFrames = 0
    /// Accepted frames only. A dropped or corrupt packet leaves a gap and does not invent samples.
    private(set) var frames: [[Int16]] = []

    mutating func reset(sessionId: UInt32) {
        self.sessionId = sessionId
        expected = 0
        packetsOk = 0
        gaps = 0
        crcErrors = 0
        flatline = false
        noiseFlag = false
        lastLeadOffMask = 0
        consecutiveZeroFrames = 0
        frames = []
    }

    mutating func noteSession(_ newSessionId: UInt32) {
        if sessionId == nil {
            sessionId = newSessionId
            return
        }
        if sessionId != newSessionId { reset(sessionId: newSessionId) }
    }

    mutating func noteStatus(leadOffMask: UInt8, flags: UInt8) {
        if leadOffMask != 0 { lastLeadOffMask = leadOffMask }
        if flags & VestBLE.Flag.flatline != 0 { flatline = true }
        if flags & VestBLE.Flag.noise != 0 { noiseFlag = true }
    }

    @discardableResult
    mutating func ingestWaveform(_ data: Data) -> Bool {
        if let packet = VestBLEPacket.decodeWaveform(data) {
            return accept(packet)
        }
        crcErrors += 1
        if let sequence = VestBLEPacket.peekWaveformSequence(data), sequence == expected {
            expected &+= 1
        }
        return false
    }

    private mutating func accept(_ packet: VestBLEPacket.Waveform) -> Bool {
        if packet.sequence < expected { return false }
        if packet.sequence > expected {
            gaps += Int(packet.sequence &- expected)
        }
        expected = packet.sequence &+ 1
        packetsOk += 1
        lastLeadOffMask = packet.leadOffMask
        noiseFlag = (packet.flags & VestBLE.Flag.noise) != 0
        let frameCount = Int(packet.frameCount)
        for index in 0 ..< frameCount {
            let frame = packet.frame(index)
            frames.append(frame)
            if frame.allSatisfy({ $0 == 0 }) {
                consecutiveZeroFrames += 1
            } else {
                consecutiveZeroFrames = 0
            }
        }
        if consecutiveZeroFrames >= Int(VestBLE.sampleRateHz) {
            flatline = true
        }
        return true
    }
}
