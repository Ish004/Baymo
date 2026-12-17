import Foundation

/// Multipeer framing around the clinic payloads. Message order is the contract in `clinic-transfer.md`.
nonisolated enum ClinicCodeFailure: String, Codable, Equatable, Sendable {
    case mismatch
    case expired

    var message: String {
        switch self {
        case .mismatch:
            "That code does not match."
        case .expired:
            "That code has expired."
        }
    }
}

nonisolated enum ClinicWireType: String, Codable, Equatable, Sendable {
    case code
    case codeResult
    case link
    case syncManifest
    case recording
    case diary
    case complete
    case cancel
    case receipt
    case chunk
}

nonisolated enum ClinicWireError: Error, Equatable {
    case unsupportedVersion(Int)
    case incomplete(String)
    case badChunk
    case tooLarge
    case notConnected
    case unreadable
}

nonisolated struct ClinicWireMessage: Codable, Equatable, Sendable {
    var version: Int
    var type: ClinicWireType
    var code: String?
    var accepted: Bool?
    var reason: ClinicCodeFailure?
    var envelope: ClinicTransferEnvelope?
    var childID: UUID?
    var newerThan: Date?
    var recordingCount: Int?
    var diaryCount: Int?
    var index: Int?
    var count: Int?
    var recording: ClinicRecordingPayload?
    var diary: ClinicDiaryPayload?
    var id: UUID?
    var data: Data?

    init(
        version: Int = ClinicTransfer.version,
        type: ClinicWireType,
        code: String? = nil,
        accepted: Bool? = nil,
        reason: ClinicCodeFailure? = nil,
        envelope: ClinicTransferEnvelope? = nil,
        childID: UUID? = nil,
        newerThan: Date? = nil,
        recordingCount: Int? = nil,
        diaryCount: Int? = nil,
        index: Int? = nil,
        count: Int? = nil,
        recording: ClinicRecordingPayload? = nil,
        diary: ClinicDiaryPayload? = nil,
        id: UUID? = nil,
        data: Data? = nil
    ) {
        self.version = version
        self.type = type
        self.code = code
        self.accepted = accepted
        self.reason = reason
        self.envelope = envelope
        self.childID = childID
        self.newerThan = newerThan
        self.recordingCount = recordingCount
        self.diaryCount = diaryCount
        self.index = index
        self.count = count
        self.recording = recording
        self.diary = diary
        self.id = id
        self.data = data
    }

    static func code(_ code: String) -> ClinicWireMessage {
        ClinicWireMessage(type: .code, code: code)
    }

    static func codeResult(accepted: Bool, reason: ClinicCodeFailure?) -> ClinicWireMessage {
        ClinicWireMessage(type: .codeResult, accepted: accepted, reason: accepted ? nil : reason)
    }

    static func link(_ payload: ClinicLinkPayload) -> ClinicWireMessage {
        ClinicWireMessage(
            type: .link,
            envelope: ClinicTransferEnvelope(version: ClinicTransfer.version, kind: .link, link: payload, sync: nil)
        )
    }

    static func syncManifest(_ payload: ClinicSyncPayload) -> ClinicWireMessage {
        ClinicWireMessage(
            type: .syncManifest,
            childID: payload.childID,
            newerThan: payload.newerThan,
            recordingCount: payload.recordingCount,
            diaryCount: payload.diaryCount
        )
    }

    static func recording(_ payload: ClinicRecordingPayload, index: Int, count: Int) -> ClinicWireMessage {
        ClinicWireMessage(type: .recording, index: index, count: count, recording: payload)
    }

    static func diary(_ payload: ClinicDiaryPayload, index: Int, count: Int) -> ClinicWireMessage {
        ClinicWireMessage(type: .diary, index: index, count: count, diary: payload)
    }

    static func complete() -> ClinicWireMessage {
        ClinicWireMessage(type: .complete)
    }

    static func cancel() -> ClinicWireMessage {
        ClinicWireMessage(type: .cancel)
    }

    static func receipt() -> ClinicWireMessage {
        ClinicWireMessage(type: .receipt)
    }
}

nonisolated enum ClinicIncoming: Equatable, Sendable {
    case code(String)
    case codeResult(accepted: Bool, reason: ClinicCodeFailure?)
    case link(ClinicLinkPayload)
    case manifest(childID: UUID, newerThan: Date?, recordings: Int, diary: Int)
    case recording(ClinicRecordingPayload, index: Int, count: Int)
    case diary(ClinicDiaryPayload, index: Int, count: Int)
    case complete
    case cancel
    case receipt

    static func make(_ message: ClinicWireMessage) throws -> ClinicIncoming {
        switch message.type {
        case .code:
            guard let code = message.code else { throw ClinicWireError.incomplete("code") }
            return .code(code)
        case .codeResult:
            guard let accepted = message.accepted else { throw ClinicWireError.incomplete("codeResult") }
            if accepted {
                return .codeResult(accepted: true, reason: nil)
            }
            return .codeResult(accepted: false, reason: message.reason ?? .mismatch)
        case .link:
            guard let envelope = message.envelope, envelope.kind == .link, let payload = envelope.link else {
                throw ClinicWireError.incomplete("link")
            }
            return .link(payload)
        case .syncManifest:
            guard
                let childID = message.childID,
                let recordings = message.recordingCount,
                let diary = message.diaryCount,
                recordings >= 0,
                diary >= 0
            else {
                throw ClinicWireError.incomplete("syncManifest")
            }
            return .manifest(childID: childID, newerThan: message.newerThan, recordings: recordings, diary: diary)
        case .recording:
            guard let recording = message.recording, let index = message.index, let count = message.count, index >= 0, count >= 0 else {
                throw ClinicWireError.incomplete("recording")
            }
            return .recording(recording, index: index, count: count)
        case .diary:
            guard let event = message.diary, let index = message.index, let count = message.count, index >= 0, count >= 0 else {
                throw ClinicWireError.incomplete("diary")
            }
            return .diary(event, index: index, count: count)
        case .complete:
            return .complete
        case .cancel:
            return .cancel
        case .receipt:
            return .receipt
        case .chunk:
            throw ClinicWireError.badChunk
        }
    }
}

/// A side commits only after the other side has confirmed the transfer.
/// Queuing `complete` is not confirmation. A cancel or a drop leaves the commit undone.
nonisolated struct ClinicTransferCommit: Equatable, Sendable {
    private(set) var awaitingReceipt = false
    private(set) var committed = false

    mutating func noteLocalComplete() {
        guard !committed else { return }
        awaitingReceipt = true
    }

    /// True only the first time a receipt arrives after the local complete.
    mutating func noteReceipt() -> Bool {
        guard awaitingReceipt, !committed else { return false }
        committed = true
        awaitingReceipt = false
        return true
    }

    mutating func noteCancelledOrDropped() {
        guard !committed else { return }
        awaitingReceipt = false
    }

    /// The Mac moves `lastSyncDate` only when `complete` covered the manifest and the session had not already dropped.
    static func mayAdvanceLastSync(completeCoversManifest: Bool, droppedBeforeComplete: Bool) -> Bool {
        completeCoversManifest && !droppedBeforeComplete
    }
}

nonisolated enum ClinicWire {
    static let chunkSize = 16 * 1024
    static let maxChunks = 8_192

    static func encode(_ message: ClinicWireMessage) throws -> Data {
        try ClinicTransferCoding.encoder().encode(message)
    }

    static func decodeMessage(_ data: Data) throws -> ClinicWireMessage {
        let message: ClinicWireMessage
        do {
            message = try ClinicTransferCoding.decoder().decode(ClinicWireMessage.self, from: data)
        } catch let error as ClinicTransferError {
            throw error
        } catch {
            throw ClinicWireError.unreadable
        }
        guard message.version == ClinicTransfer.version else {
            throw ClinicWireError.unsupportedVersion(message.version)
        }
        return message
    }

    /// One data blob per frame. Small messages are sent as themselves. Larger ones become `chunk` frames.
    static func frames(for message: ClinicWireMessage) throws -> [Data] {
        let json = try encode(message)
        if message.type == .chunk || json.count <= chunkSize {
            return [json]
        }
        var slices: [Data] = []
        var offset = 0
        while offset < json.count {
            let end = min(offset + chunkSize, json.count)
            slices.append(json.subdata(in: offset..<end))
            offset = end
        }
        guard slices.count <= maxChunks else { throw ClinicWireError.tooLarge }
        let chunkID = UUID()
        return try slices.enumerated().map { index, slice in
            try encode(ClinicWireMessage(
                type: .chunk,
                index: index,
                count: slices.count,
                id: chunkID,
                data: slice
            ))
        }
    }
}

nonisolated struct ClinicChunkAssembler {
    private var parts: [UUID: [Int: Data]] = [:]
    private var expected: [UUID: Int] = [:]

    mutating func add(id: UUID, index: Int, count: Int, data: Data) throws -> Data? {
        guard (1...ClinicWire.maxChunks).contains(count), (0..<count).contains(index), !data.isEmpty, data.count <= ClinicWire.chunkSize else {
            throw ClinicWireError.badChunk
        }
        if let previous = expected[id], previous != count {
            throw ClinicWireError.badChunk
        }
        expected[id] = count
        parts[id, default: [:]][index] = data
        let stored = parts[id] ?? [:]
        guard stored.count == count else { return nil }
        var joined = Data()
        for position in 0..<count {
            guard let slice = stored[position] else { return nil }
            joined.append(slice)
        }
        parts[id] = nil
        expected[id] = nil
        return joined
    }
}

nonisolated struct ClinicWireInbox {
    private var assembler = ClinicChunkAssembler()

    mutating func take(_ data: Data) throws -> ClinicIncoming? {
        let message = try ClinicWire.decodeMessage(data)
        if message.type == .chunk {
            guard let id = message.id, let index = message.index, let count = message.count, let slice = message.data else {
                throw ClinicWireError.incomplete("chunk")
            }
            guard let joined = try assembler.add(id: id, index: index, count: count, data: slice) else {
                return nil
            }
            let inner = try ClinicWire.decodeMessage(joined)
            guard inner.type != .chunk else { throw ClinicWireError.badChunk }
            return try ClinicIncoming.make(inner)
        }
        return try ClinicIncoming.make(message)
    }
}

/// Decides when a link payload may be applied. A link without the following `complete` stays unapplied.
nonisolated struct ClinicLinkExchange: Equatable, Sendable {
    private var accepted = false
    private var held: ClinicLinkPayload?
    private var closed = false

    var hasAcceptedCode: Bool { accepted }

    mutating func receive(_ incoming: ClinicIncoming) -> ClinicLinkStep {
        guard !closed else { return .ignored }
        switch incoming {
        case .codeResult(let accepted, _):
            if !accepted {
                closed = true
                held = nil
                return .rejected
            }
            self.accepted = true
            return .waiting
        case .link(let payload):
            guard accepted else {
                closed = true
                return .failed
            }
            held = payload
            return .waiting
        case .complete:
            guard accepted, let held else {
                closed = true
                return .failed
            }
            closed = true
            return .finished(held)
        default:
            return .waiting
        }
    }
}

nonisolated enum ClinicLinkStep: Equatable, Sendable {
    case waiting
    case rejected
    case failed
    case finished(ClinicLinkPayload)
    case ignored
}
