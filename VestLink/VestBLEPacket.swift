import Foundation

nonisolated enum VestBLEPacket {
    /// CRC-16/IBM (ARC): poly 0xA001, init 0xFFFF, reflected, no final xor.
    static func crc16(_ data: Data) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in data {
            crc ^= UInt16(byte)
            for _ in 0 ..< 8 {
                if crc & 1 != 0 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }

    struct Waveform: Sendable, Equatable {
        let flags: UInt8
        let sequence: UInt16
        let frameCount: UInt8
        let leadOffMask: UInt8
        /// Frame-major samples: frameCount × 5 Int16 microvolts.
        let samples: [Int16]

        func frame(_ index: Int) -> [Int16] {
            let start = index * Int(VestBLE.channelCount)
            return Array(samples[start ..< start + Int(VestBLE.channelCount)])
        }
    }

    static func encodeWaveform(flags: UInt8, sequence: UInt16, leadOffMask: UInt8, samples: [Int16]) -> Data {
        let channelCount = Int(VestBLE.channelCount)
        precondition(samples.count % channelCount == 0)
        let frameCount = samples.count / channelCount
        precondition(frameCount >= 1 && frameCount <= Int(VestBLE.maxFramesPerPacket))

        var data = Data(capacity: 6 + samples.count * 2 + 2)
        data.append(VestBLE.version)
        data.append(flags)
        appendUInt16(sequence, to: &data)
        data.append(UInt8(frameCount))
        data.append(leadOffMask)
        for sample in samples {
            appendInt16(sample, to: &data)
        }
        let crc = crc16(data)
        appendUInt16(crc, to: &data)
        return data
    }

    static func decodeWaveform(_ data: Data) -> Waveform? {
        guard data.count >= 8 else { return nil }
        guard data[0] == VestBLE.version else { return nil }

        let flags = data[1]
        let sequence = readUInt16(data, at: 2)
        let frameCount = data[4]
        let leadOffMask = data[5]
        guard frameCount >= 1, frameCount <= VestBLE.maxFramesPerPacket else { return nil }

        let sampleBytes = Int(frameCount) * Int(VestBLE.channelCount) * 2
        let expectedLength = 6 + sampleBytes + 2
        guard data.count == expectedLength else { return nil }

        let payload = data.prefix(expectedLength - 2)
        guard crc16(Data(payload)) == readUInt16(data, at: expectedLength - 2) else { return nil }

        var samples: [Int16] = []
        samples.reserveCapacity(Int(frameCount) * Int(VestBLE.channelCount))
        var offset = 6
        for _ in 0 ..< (Int(frameCount) * Int(VestBLE.channelCount)) {
            samples.append(readInt16(data, at: offset))
            offset += 2
        }
        return Waveform(flags: flags, sequence: sequence, frameCount: frameCount, leadOffMask: leadOffMask, samples: samples)
    }

    /// Sequence before CRC validation, so a bad CRC can still be counted as a gap.
    static func peekWaveformSequence(_ data: Data) -> UInt16? {
        guard data.count >= 4, data[0] == VestBLE.version else { return nil }
        return readUInt16(data, at: 2)
    }

    struct Status: Sendable, Equatable {
        var state: VestBLEStreamState
        var scenarioId: UInt8
        var channelCount: UInt8 = VestBLE.channelCount
        var sampleRateHz: UInt16 = VestBLE.sampleRateHz
        var sessionId: UInt32
        var lastSequence: UInt16
        var leadOffMask: UInt8
        var flags: UInt8
        var durationSeconds: UInt16 = 0
    }

    static func encodeStatus(_ status: Status) -> Data {
        var data = Data(capacity: 18)
        data.append(VestBLE.version)
        data.append(status.state.rawValue)
        data.append(status.scenarioId)
        data.append(status.channelCount)
        appendUInt16(status.sampleRateHz, to: &data)
        appendUInt32(status.sessionId, to: &data)
        appendUInt16(status.lastSequence, to: &data)
        data.append(status.leadOffMask)
        data.append(status.flags)
        appendUInt16(status.durationSeconds, to: &data)
        let crc = crc16(data)
        appendUInt16(crc, to: &data)
        return data
    }

    static func decodeStatus(_ data: Data) -> Status? {
        guard data.count == 18, data[0] == VestBLE.version else { return nil }
        guard crc16(Data(data.prefix(16))) == readUInt16(data, at: 16) else { return nil }
        guard let state = VestBLEStreamState(rawValue: data[1]) else { return nil }
        return Status(
            state: state,
            scenarioId: data[2],
            channelCount: data[3],
            sampleRateHz: readUInt16(data, at: 4),
            sessionId: readUInt32(data, at: 6),
            lastSequence: readUInt16(data, at: 10),
            leadOffMask: data[12],
            flags: data[13],
            durationSeconds: readUInt16(data, at: 14)
        )
    }

    struct Control: Sendable, Equatable {
        var command: VestBLECommand
        var durationSeconds: UInt16
    }

    static func encodeControl(_ control: Control) -> Data {
        var data = Data(capacity: 6)
        data.append(VestBLE.version)
        data.append(control.command.rawValue)
        appendUInt16(control.durationSeconds, to: &data)
        let crc = crc16(data)
        appendUInt16(crc, to: &data)
        return data
    }

    static func decodeControl(_ data: Data) -> Control? {
        guard data.count == 6, data[0] == VestBLE.version else { return nil }
        guard crc16(Data(data.prefix(4))) == readUInt16(data, at: 4) else { return nil }
        guard let command = VestBLECommand(rawValue: data[1]) else { return nil }
        return Control(command: command, durationSeconds: readUInt16(data, at: 2))
    }

    private static func appendUInt16(_ value: UInt16, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendInt16(_ value: Int16, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readInt16(_ data: Data, at offset: Int) -> Int16 {
        Int16(bitPattern: readUInt16(data, at: offset))
    }
}
