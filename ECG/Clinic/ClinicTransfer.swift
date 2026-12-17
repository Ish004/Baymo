import Foundation

/// Clinic JSON shared with Baymo Doctor. Field names match `clinic-transfer.md`.
/// Dates use ISO-8601. This file does not open a session.
nonisolated enum ClinicTransfer {
    static let version = 1
    static let serviceType = "baymo-clinic"
    static let codeDigitCount = 6
    static let codeLifetime: TimeInterval = 5 * 60

    static func codeIsExpired(issuedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(issuedAt) >= codeLifetime
    }

    /// Strictly newer than the cursor. A nil cursor includes the whole history.
    /// An item timestamp equal to the cursor is not new.
    static func isNewer(_ date: Date, than cursor: Date?) -> Bool {
        guard let cursor else { return true }
        return date > cursor
    }
}

nonisolated enum ClinicLinkCopy {
    static let unmatched = "This code doesn't match our records. Please check with your doctor and try again."
    static let subtitle = "This is provided by your doctor to connect your phone to your child's health records."
    static let privacy = "Your child's ECG baseline stays private during setup."
    static let connectedTitle = "Profile connected"
    static let connectedDetail = "The monitoring profile is now securely linked."
    static let connecting = "Connecting to your doctor's computer…"
    static let direct = "The phone connects directly to this Mac. Nothing is sent online."
}

nonisolated enum ClinicNearby {
    static let displayName = "Baymo"
    static let roleKey = "role"
    static let linkRole = "link"
    static let syncRole = "sync"
}

nonisolated enum ClinicNearbyCode {
    static func make() -> String {
        String(format: "%0\(ClinicTransfer.codeDigitCount)d", Int.random(in: 0...999_999))
    }

    static func digits(from text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(ClinicTransfer.codeDigitCount))
    }

    static func isWellFormed(_ code: String) -> Bool {
        code.count == ClinicTransfer.codeDigitCount && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    static func remaining(issuedAt: Date, now: Date) -> TimeInterval {
        max(0, ClinicTransfer.codeLifetime - now.timeIntervalSince(issuedAt))
    }

    static func countdown(issuedAt: Date, now: Date) -> String {
        let seconds = Int(remaining(issuedAt: issuedAt, now: now).rounded(.down))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// Display form only. The wire value has no space.
    static func grouped(_ code: String) -> String {
        guard code.count == 6 else { return code }
        let middle = code.index(code.startIndex, offsetBy: 3)
        return "\(code[..<middle]) \(code[middle...])"
    }
}

nonisolated enum ClinicTransferKind: String, Codable, Equatable, Sendable {
    case link
    case sync
}

nonisolated enum ClinicTransferError: Error, Equatable {
    case unsupportedVersion(Int)
    case incompletePayload(ClinicTransferKind)
}

nonisolated enum ClinicTransferCoding {
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

nonisolated enum ClinicChildSex: String, Codable, Equatable, Sendable {
    case male
    case female
    case other
}

/// Names the Mac already uses. `abnormal` on this phone is sent as `changeDetected`.
nonisolated enum ParentRecordingStatus: String, Codable, Equatable, Sendable {
    case noChange
    case changeDetected
    case urgent
    case unsure
    case missed
    case notAnalyzed
}

nonisolated enum ClinicDiaryKind: String, Codable, Equatable, Sendable {
    case symptom
    case activity
    case journal
}

nonisolated enum ScheduleCadence: Equatable, Sendable, Hashable {
    case everyDay
    case specificWeekdays
    case timesPerWeek(Int)

    static let everyDayKey = "everyDay"
    static let specificWeekdaysKey = "specificWeekdays"
    static let timesPerWeekKey = "timesPerWeek"
}

extension ScheduleCadence: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind
        case timesPerWeek
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case Self.everyDayKey:
            self = .everyDay
        case Self.specificWeekdaysKey:
            self = .specificWeekdays
        case Self.timesPerWeekKey:
            let count = try container.decode(Int.self, forKey: .timesPerWeek)
            guard count >= 1 else {
                throw DecodingError.dataCorruptedError(
                    forKey: .timesPerWeek,
                    in: container,
                    debugDescription: "timesPerWeek must be at least 1."
                )
            }
            self = .timesPerWeek(count)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind,
                in: container,
                debugDescription: "Unknown schedule kind \(kind)."
            )
        }
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .everyDay:
            try container.encode(Self.everyDayKey, forKey: .kind)
        case .specificWeekdays:
            try container.encode(Self.specificWeekdaysKey, forKey: .kind)
        case .timesPerWeek(let count):
            try container.encode(Self.timesPerWeekKey, forKey: .kind)
            try container.encode(count, forKey: .timesPerWeek)
        }
    }
}

nonisolated struct StoredECGLead: Codable, Equatable, Sendable {
    var name: String
    var sampleRate: Double
    var samples: [Float]
}

nonisolated struct StoredECGPayload: Codable, Equatable, Sendable {
    var leads: [StoredECGLead]

    static let empty = StoredECGPayload(leads: [])
}

nonisolated struct ClinicTransferEnvelope: Equatable, Sendable {
    var version: Int
    var kind: ClinicTransferKind
    var link: ClinicLinkPayload?
    var sync: ClinicSyncPayload?
}

extension ClinicTransferEnvelope: Codable {
    private enum CodingKeys: String, CodingKey {
        case version
        case kind
        case link
        case sync
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard version == ClinicTransfer.version else {
            throw ClinicTransferError.unsupportedVersion(version)
        }
        let kind = try container.decode(ClinicTransferKind.self, forKey: .kind)
        let link = try container.decodeIfPresent(ClinicLinkPayload.self, forKey: .link)
        let sync = try container.decodeIfPresent(ClinicSyncPayload.self, forKey: .sync)
        switch kind {
        case .link:
            guard link != nil, sync == nil else { throw ClinicTransferError.incompletePayload(.link) }
        case .sync:
            guard sync != nil, link == nil else { throw ClinicTransferError.incompletePayload(.sync) }
        }
        self.version = version
        self.kind = kind
        self.link = link
        self.sync = sync
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(link, forKey: .link)
        try container.encodeIfPresent(sync, forKey: .sync)
    }
}

nonisolated struct ClinicLinkPayload: Equatable, Sendable {
    var profile: ClinicProfilePayload
    var baseline: ClinicBaselinePayload?
    var schedule: ClinicSchedulePayload
}

extension ClinicLinkPayload: Codable {}

nonisolated struct ClinicProfilePayload: Codable, Equatable, Sendable {
    var id: UUID
    var fullName: String
    var nickname: String
    var birthDate: Date
    var sex: ClinicChildSex
    var conditionText: String
    var setupNotes: String
}

nonisolated struct ClinicBaselinePayload: Codable, Equatable, Sendable {
    var id: UUID
    var version: Int
    var fileName: String
    var recordedAt: Date
    var createdAt: Date
    var recording: StoredECGPayload
}

nonisolated struct ClinicSchedulePayload: Codable, Equatable, Sendable {
    var cadence: ScheduleCadence
    var weekdays: [Int]
    var durationMinutes: Int
    var reminderHour: Int
    var reminderMinute: Int
    var recordWhenSymptoms: Bool
}

nonisolated struct ClinicSyncPayload: Equatable, Sendable {
    var childID: UUID
    var newerThan: Date?
    var recordings: [ClinicRecordingPayload]
    var diary: [ClinicDiaryPayload]

    var recordingCount: Int { recordings.count }
    var diaryCount: Int { diary.count }
}

extension ClinicSyncPayload: Codable {}

nonisolated struct ClinicRecordingPayload: Codable, Equatable, Sendable {
    var id: UUID
    var startDate: Date
    var duration: TimeInterval
    var parentStatus: ParentRecordingStatus
    var heartRate: Int?
    var prMS: Int?
    var qrsMS: Int?
    var axisDegrees: Int?
    var signalQuality: String
    var samples: StoredECGPayload
}

nonisolated struct ClinicDiaryPayload: Codable, Equatable, Sendable {
    var id: UUID
    var kind: ClinicDiaryKind
    var startedAt: Date
    var text: String
    var symptomName: String?
}
