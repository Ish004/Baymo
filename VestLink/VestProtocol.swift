import Foundation
import CryptoKit

/// Versioned test-device contract shared by Baymo and the separate simulator app.
/// Samples are interleaved Float32 values in mV: I, II, V1 at 250 Hz.
nonisolated enum VestProtocol {
    static let version = 1
    static let serviceType = "_baymo-vest._tcp"
    static let sampleRate = 250
    static let leads = ["I", "II", "V1"]
    static let electrodes = ["ra", "la", "rl", "ll", "v1"]
    static let maxFrameBytes = 128 * 1024
    static let maxDuration = 600

    static func sampleBytes(_ samples: [Float]) -> Data {
        var data = Data(capacity: samples.count * 4)
        for sample in samples {
            var bits = sample.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }
        return data
    }

    static func digest(_ samples: [Float]) -> String {
        SHA256.hash(data: sampleBytes(samples)).map { String(format: "%02x", $0) }.joined()
    }
}

nonisolated struct VestTelemetry: Codable, Equatable, Sendable {
    var connected = true
    var contacts = Dictionary(uniqueKeysWithValues: VestProtocol.electrodes.map { ($0, true) })
    var heartbeat = true
    var moving = false
    var battery = 100
    var recording = false

    var ready: Bool { connected && battery > 0 && heartbeat && VestProtocol.electrodes.allSatisfy { contacts[$0] == true } }
    var valid: Bool { (0...100).contains(battery) && Set(contacts.keys) == Set(VestProtocol.electrodes) }
}

nonisolated struct VestMetadata: Codable, Equatable, Sendable {
    var startedAt = Date()
    var sampleRate = VestProtocol.sampleRate
    var leads = VestProtocol.leads
    var unit = "mV"
    var durationSeconds: Int
    var origin = "simulated"
    var generatorVersion = "synthetic-vest-1"
    var demoOutcome: VestDemoOutcome?

    var valid: Bool {
        sampleRate == VestProtocol.sampleRate && leads == VestProtocol.leads && unit == "mV"
            && (1...VestProtocol.maxDuration).contains(durationSeconds) && origin == "simulated"
            && startedAt.timeIntervalSince1970.isFinite
    }
}

nonisolated struct VestMessage: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case pair, paired, status, start, started, cancel, cancelled, samples, finished, received, error, revised
    }
    var version = VestProtocol.version
    var kind: Kind
    var commandID: UUID?
    var sessionID: UUID?
    var code: String?
    var name: String?
    var durationSeconds: Int?
    var telemetry: VestTelemetry?
    var metadata: VestMetadata?
    var sequence: Int?
    var offset: Int?
    var samples: [Float]?
    var totalSamples: Int?
    var digest: String?
    var detail: String?
}

nonisolated enum VestLinkError: LocalizedError, Equatable {
    case invalid(String)
    case disconnected
    case timedOut(String)
    var errorDescription: String? {
        switch self {
        case .invalid(let detail): detail
        case .disconnected: "Simulator disconnected. Reconnect it and start a new recording."
        case .timedOut(let detail): detail
        }
    }
}

/// A TCP read can contain half a frame or several frames. All allocations are bounded.
nonisolated struct VestFrameDecoder {
    private var buffer = Data()
    mutating func append(_ bytes: Data) throws -> [VestMessage] {
        guard buffer.count + bytes.count <= VestProtocol.maxFrameBytes * 2 else {
            throw VestLinkError.invalid("Simulator frame is too large.")
        }
        buffer.append(bytes)
        var result: [VestMessage] = []
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard length > 0 && length <= VestProtocol.maxFrameBytes else {
                throw VestLinkError.invalid("Invalid simulator frame length.")
            }
            guard buffer.count >= length + 4 else { break }
            let data = Data(buffer.dropFirst(4).prefix(length))
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            let message = try decoder.decode(VestMessage.self, from: data)
            guard message.version == VestProtocol.version else {
                throw VestLinkError.invalid("Simulator protocol version is not supported.")
            }
            result.append(message)
            buffer = Data(buffer.dropFirst(length + 4))
        }
        return result
    }
    static func encode(_ message: VestMessage) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let json = try encoder.encode(message)
        guard json.count <= VestProtocol.maxFrameBytes else { throw VestLinkError.invalid("Simulator frame is too large.") }
        var length = UInt32(json.count).bigEndian
        var frame = withUnsafeBytes(of: &length) { Data($0) }
        frame.append(json)
        return frame
    }
}

/// Only a matching FINISHED with the exact count and hash can commit this recording.
nonisolated struct VestRecordingBuffer {
    let sessionID: UUID
    private(set) var metadata: VestMetadata
    private(set) var interleaved: [Float] = []
    private(set) var nextSequence = 0
    private(set) var isFinished = false
    var sampleCount: Int { interleaved.count / VestProtocol.leads.count }
    var expectedCount: Int { metadata.sampleRate * metadata.durationSeconds }

    init(sessionID: UUID, metadata: VestMetadata) throws {
        guard metadata.valid else { throw VestLinkError.invalid("Unsupported ECG format from simulator.") }
        self.sessionID = sessionID
        self.metadata = metadata
    }

    mutating func append(_ message: VestMessage) throws {
        guard message.sessionID == sessionID else { return } // Late data from a discarded attempt.
        guard !isFinished, message.kind == .samples, message.sequence == nextSequence,
              message.offset == sampleCount, let values = message.samples,
              !values.isEmpty, values.count % metadata.leads.count == 0,
              values.count <= metadata.sampleRate * metadata.leads.count,
              sampleCount + values.count / metadata.leads.count <= expectedCount,
              values.allSatisfy({ $0.isFinite && abs($0) <= 100 }) else {
            throw VestLinkError.invalid("ECG packets are missing, duplicated or invalid. Start a new recording.")
        }
        interleaved.append(contentsOf: values)
        nextSequence += 1
    }

    mutating func finish(_ message: VestMessage) throws {
        guard !isFinished, message.kind == .finished, message.sessionID == sessionID,
              message.sequence == nextSequence, message.totalSamples == expectedCount,
              sampleCount == expectedCount, message.digest == VestProtocol.digest(interleaved) else {
            throw VestLinkError.invalid("The simulator did not deliver a complete ECG. Start a new recording.")
        }
        isFinished = true
    }

    /// The simulator changed the length of this same attempt. Already-received samples stay.
    mutating func revise(durationSeconds: Int) throws {
        guard !isFinished else { throw VestLinkError.invalid("The recording has already finished.") }
        guard (1...VestProtocol.maxDuration).contains(durationSeconds) else {
            throw VestLinkError.invalid("Unsupported recording duration.")
        }
        let minimum = max(1, (sampleCount + metadata.sampleRate - 1) / metadata.sampleRate)
        guard durationSeconds >= minimum else {
            throw VestLinkError.invalid("The recording is already longer than that.")
        }
        metadata.durationSeconds = durationSeconds
    }

    func channel(_ index: Int) -> [Float] {
        stride(from: index, to: interleaved.count, by: metadata.leads.count).map { interleaved[$0] }
    }
}
