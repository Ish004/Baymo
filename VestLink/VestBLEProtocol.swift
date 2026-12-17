import Foundation

/// Provisional Bluetooth stand-in brought across from the ecg-test vest simulator.
/// Not the production vest interface. Samples are Int16 microvolts, little-endian, five leads at 250 Hz.
nonisolated enum VestBLE {
    static let version: UInt8 = 1
    static let sampleRateHz: UInt16 = 250
    static let channelCount: UInt8 = 5
    static let maxFramesPerPacket: UInt8 = 12
    static let defaultFramesPerPacket: UInt8 = 12
    static let waveformPayloadBytes: Int = 128
    static let advertisedName = "VestSim"
    static let minimumDuration: UInt16 = 1
    static let maximumDuration: UInt16 = 900

    static let serviceUUID = "8F3A1C20-6B5E-4D2A-9C11-7E4B0A6D5F10"
    static let waveformCharacteristicUUID = "8F3A1C21-6B5E-4D2A-9C11-7E4B0A6D5F10"
    static let statusCharacteristicUUID = "8F3A1C22-6B5E-4D2A-9C11-7E4B0A6D5F10"
    static let controlCharacteristicUUID = "8F3A1C23-6B5E-4D2A-9C11-7E4B0A6D5F10"

    static let leads = ["I", "II", "III", "aVR", "V1"]

    static func accepts(duration: UInt16) -> Bool {
        (minimumDuration...maximumDuration).contains(duration)
    }

    enum Flag {
        static let flatline: UInt8 = 1 << 0
        static let noise: UInt8 = 1 << 1
    }
}

nonisolated enum VestBLELead: Int, CaseIterable, Sendable, Identifiable, Hashable {
    case I = 0
    case II = 1
    case III = 2
    case AVR = 3
    case V1 = 4

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .I: return "I"
        case .II: return "II"
        case .III: return "III"
        case .AVR: return "aVR"
        case .V1: return "V1"
        }
    }

    var maskBit: UInt8 { 1 << rawValue }
}

nonisolated enum VestBLEStreamState: UInt8, Sendable {
    case idle = 0
    case advertising = 1
    case streaming = 2
    case stopped = 3
}

nonisolated enum VestBLECommand: UInt8, Sendable {
    case start = 1
    case stop = 2
}

nonisolated enum VestBLEScenarioKind: UInt8, CaseIterable, Sendable, Identifiable {
    case clean = 0
    case disconnect = 1
    case packetLoss = 2
    case flatline = 3
    case noise = 4
    case leadOff = 5
    case badCRC = 6

    var id: UInt8 { rawValue }

    var displayName: String {
        switch self {
        case .clean: return "Clean loop"
        case .disconnect: return "Disconnect"
        case .packetLoss: return "Packet loss"
        case .flatline: return "Flatline"
        case .noise: return "Noise"
        case .leadOff: return "Lead-off"
        case .badCRC: return "Bad CRC"
        }
    }

    var needsLead: Bool {
        switch self {
        case .flatline, .noise, .leadOff: return true
        default: return false
        }
    }
}

nonisolated enum VestBLEScenario: Sendable, Hashable {
    case clean
    case disconnect
    case packetLoss
    case flatline(lead: VestBLELead, allChannels: Bool)
    case noise(lead: VestBLELead)
    case leadOff(lead: VestBLELead)
    case badCRC

    var kind: VestBLEScenarioKind {
        switch self {
        case .clean: return .clean
        case .disconnect: return .disconnect
        case .packetLoss: return .packetLoss
        case .flatline: return .flatline
        case .noise: return .noise
        case .leadOff: return .leadOff
        case .badCRC: return .badCRC
        }
    }

    var scenarioId: UInt8 { kind.rawValue }

    static func from(kind: VestBLEScenarioKind, lead: VestBLELead = .II, allChannels: Bool = false) -> VestBLEScenario {
        switch kind {
        case .clean: return .clean
        case .disconnect: return .disconnect
        case .packetLoss: return .packetLoss
        case .flatline: return .flatline(lead: lead, allChannels: allChannels)
        case .noise: return .noise(lead: lead)
        case .leadOff: return .leadOff(lead: lead)
        case .badCRC: return .badCRC
        }
    }
}

/// Scripted presentation outcome, independent of the waveform and transport faults.
/// Status flags bits 4–6 are reserved for this test-only extension; zero is legacy capture-only.
nonisolated enum VestDemoOutcome: UInt8, CaseIterable, Codable, Sendable, Identifiable {
    case savedOnly = 0, usual = 1, changed = 2, unclear = 3
    var id: Self { self }
    var title: String {
        switch self {
        case .savedOnly: "Automatic (no override)"
        case .usual: "All looks good"
        case .changed: "Change detected"
        case .unclear: "Unable to determine"
        }
    }
    var statusFlags: UInt8 { rawValue << 4 }
    static func from(statusFlags: UInt8) -> Self {
        Self(rawValue: (statusFlags >> 4) & 0x07) ?? .savedOnly
    }
}
