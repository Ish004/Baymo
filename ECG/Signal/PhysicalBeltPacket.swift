import Foundation

/// The RCBE belt's Bluetooth notify payload. Not the VestSim GATT protocol.
nonisolated enum PhysicalBelt {
    static let advertisedName = "ECG_Pediatric_Belt"
    static let serviceUUID = "4FAFC201-1FB5-459E-8FCC-C5C9C331914B"
    static let waveformCharacteristicUUID = "BEB5483E-36E1-4688-B7F5-EA07361B26A8"
    static let batteryServiceUUID = "180F"
    static let batteryCharacteristicUUID = "2A19"
    static let packetBytes = 200
    static let channelCount = 3
    static let framesPerPacket = 15
    /// The notify is 200 bytes. The last five counts are always zero and are not samples.
    static let paddingBytes = 20
    /// Fewer frames than this per requested second means the stream failed.
    static let minimumFramesPerSecond = 10
    /// Packet order. The belt does not name which electrode is which. These are the three it measures.
    static let leads: [ECGLead] = [.i, .ii, .v1]

    /// Fifteen frames of three little-endian 24-bit counts stored in 32-bit slots. The trailing 20 bytes are ignored. Any other length is ignored.
    static func decode(_ data: Data) -> [[Int32]]? {
        guard data.count == packetBytes else { return nil }
        var frames: [[Int32]] = []
        frames.reserveCapacity(framesPerPacket)
        for frame in 0 ..< framesPerPacket {
            var samples: [Int32] = []
            samples.reserveCapacity(channelCount)
            for channel in 0 ..< channelCount {
                let offset = (frame * channelCount + channel) * 4
                let word = UInt32(data[offset])
                    | (UInt32(data[offset + 1]) << 8)
                    | (UInt32(data[offset + 2]) << 16)
                    | (UInt32(data[offset + 3]) << 24)
                samples.append(Int32(bitPattern: word))
            }
            frames.append(samples)
        }
        return frames
    }

    /// Standard Battery Level is one byte, 0–100. Zero is not shown: this belt has reported 0 while it still had charge.
    static func batteryPercent(from data: Data) -> Int? {
        guard let byte = data.first else { return nil }
        let percent = Int(byte)
        guard (1...100).contains(percent) else { return nil }
        return percent
    }
}

/// Turns accepted belt frames into the recording Baymo already stores.
/// Counts stay as counts. Analysis applies the paper's millivolt scale later, on a copy.
nonisolated enum PhysicalBeltCapture {
    static func recording(frames: [[Int32]], started: Date, sampleRate: Double) -> ECGRecording {
        let channels = PhysicalBelt.leads.enumerated().map { index, lead in
            let samples = frames.map { frame -> Float in
                guard index < frame.count else { return 0 }
                return Float(frame[index])
            }
            return ECGChannel(lead: lead, waveform: Waveform(samples: samples, sampleRate: sampleRate))
        }
        return ECGRecording(
            device: .vest,
            deviceModel: "RCBE belt",
            startDate: started,
            channels: channels,
            origin: .device,
            acquisition: ECGAcquisition(
                protocolVersion: 1,
                generatorVersion: "rcbe-belt-1",
                unit: "ADC counts",
                remoteStartedAt: started,
                receivedAt: Date(),
                telemetry: []
            )
        )
    }
}
