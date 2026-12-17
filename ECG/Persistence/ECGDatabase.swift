import Foundation
import SwiftData

/// Everything the app keeps between launches, apart from the doctor PIN.
nonisolated struct SavedPlan: Codable, Sendable {
    var child: ChildProfile
    var baseline: Baseline
    /// Every version of the doctor's recording plan.
    var plans: PlanHistory
    var lastVisit: Date
    var nextVisit: Date
    /// The parent's reminder times, one per check of an at-rest plan.
    var reminderTimes: [Date]
    var hasCompletedSetup: Bool
    var preferredDevice: RecordingDevice
    var completedRecordings: [RecordingDevice: Int]
    var snoozedUntil: Date?
    var failedPINAttempts: Int
    var pinLockedUntil: Date?
    var preferences = AppPreferences()
    var patientID: UUID?
    var activeBaselineID: UUID?
}

@MainActor
final class ECGDatabase {
    private typealias CarePlanRecord = SchemaV4.CarePlanRecord
    private typealias PlanVersionRecord = SchemaV4.PlanVersionRecord
    private typealias RecordingRecord = SchemaV4.RecordingRecord
    private typealias DiaryEntryRecord = SchemaV4.DiaryEntryRecord

    /// Shared with background work, such as the export, which reads through its own `ModelContext`.
    nonisolated let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    /// The baseline whose signal the plan record holds, so saving the plan re-encodes the signal only when the baseline changes.
    private var storedBaseline: BaselineStamp?
    /// The plan versions on disk, so saving the plan rewrites them only when they change.
    private var storedPlans: PlanHistory?

    private struct BaselineStamp: Equatable {
        var recordedAt: Date
        var device: RecordingDevice
        var signalID: UUID?
        var signalStart: Date?
        var signalLength: TimeInterval?

        init(_ baseline: Baseline) {
            recordedAt = baseline.recordedAt
            device = baseline.device
            signalID = baseline.recording?.id
            signalStart = baseline.recording?.startDate
            signalLength = baseline.recording?.duration
        }
    }

    /// Tests pass their own container, for example one whose saves fail.
    init(container: ModelContainer) {
        self.container = container
    }

    nonisolated static var defaultURL: URL {
        // Keep the V2 URL; schema migrations preserve the existing profile and history.
        URL.applicationSupportDirectory.appending(path: "ECG-2.store")
    }

    static func inMemory() -> ECGDatabase {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        // An in-memory container with a fixed schema cannot fail to open.
        let container = try! ModelContainer(
            for: Schema(versionedSchema: SchemaV4.self),
            migrationPlan: ECGMigrationPlan.self,
            configurations: configuration
        )
        return ECGDatabase(container: container)
    }

    static func onDisk(at url: URL = ECGDatabase.defaultURL) throws -> ECGDatabase {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV4.self),
            migrationPlan: ECGMigrationPlan.self,
            // Health data stays on this phone.
            configurations: ModelConfiguration(url: url, cloudKitDatabase: .none)
        )
        return ECGDatabase(container: container)
    }

    // MARK: Plan

    /// `nil` when no plan was saved. Throws when the saved data can't be read, which is not the same as nothing saved.
    func loadPlan() throws -> SavedPlan? {
        guard let record = try context.fetch(FetchDescriptor<CarePlanRecord>()).first else { return nil }
        let signal = record.baselineSignal.flatMap { try? ECGSignalCoder.decode($0) }
        var completed: [RecordingDevice: Int] = [:]
        for (key, count) in record.completedRecordings {
            if let device = RecordingDevice(rawValue: key) { completed[device] = count }
        }
        let versions = try context.fetch(FetchDescriptor<PlanVersionRecord>(sortBy: [SortDescriptor(\.effectiveFrom)]))
        // Adopted in order, so each version starts at the start of its day and a day has one version.
        var plans = PlanHistory([])
        for version in versions {
            plans.adopt(Self.plan(from: version))
        }
        var plan = SavedPlan(
            child: ChildProfile(
                name: record.childName,
                birthDate: record.childBirthDate,
                condition: HeartCondition(rawValue: record.conditionRaw) ?? .other,
                careTeamName: record.careTeamName,
                careTeamPhone: record.careTeamPhone,
                heightCM: record.childHeightCM, weightKG: record.childWeightKG, photo: record.childPhoto
            ),
            baseline: Baseline(
                recordedAt: record.baselineRecordedAt,
                heartRate: record.baselineHeartRate,
                source: record.baselineSource,
                device: RecordingDevice(rawValue: record.baselineDeviceRaw) ?? .vest,
                recording: signal
            ),
            plans: plans,
            lastVisit: record.lastVisit,
            nextVisit: record.nextVisit,
            reminderTimes: record.reminderTimes,
            hasCompletedSetup: record.hasCompletedSetup,
            preferredDevice: RecordingDevice(rawValue: record.preferredDeviceRaw) ?? .vest,
            completedRecordings: completed,
            snoozedUntil: record.snoozedUntil,
            failedPINAttempts: record.failedPINAttempts,
            pinLockedUntil: record.pinLockedUntil,
            preferences: try record.preferencesData.map { try JSONDecoder().decode(AppPreferences.self, from: $0) } ?? AppPreferences()
        )
        plan.patientID = record.patientID
        plan.activeBaselineID = record.activeBaselineID
        storedBaseline = BaselineStamp(plan.baseline)
        storedPlans = plans
        return plan
    }

    func savePlan(_ plan: SavedPlan) throws {
        try writePlan(plan)
        try context.save()
    }

    private func writePlan(_ plan: SavedPlan) throws {
        var completed: [String: Int] = [:]
        for (device, count) in plan.completedRecordings { completed[device.rawValue] = count }

        let record: CarePlanRecord
        if let saved = try context.fetch(FetchDescriptor<CarePlanRecord>()).first {
            record = saved
        } else {
            record = CarePlanRecord(
                childName: "", childBirthDate: .now, conditionRaw: "", careTeamName: "",
                careTeamPhone: "", lastVisit: .now, nextVisit: .now, reminderTimes: [],
                baselineRecordedAt: .now, baselineHeartRate: 0, baselineSource: "",
                baselineDeviceRaw: "", baselineSignal: nil, hasCompletedSetup: false,
                preferredDeviceRaw: "", completedRecordings: [:], snoozedUntil: nil,
                failedPINAttempts: 0, pinLockedUntil: nil
            )
            context.insert(record)
            storedBaseline = nil
            storedPlans = nil
        }
        record.patientID = plan.patientID
        record.activeBaselineID = plan.activeBaselineID
        record.childName = plan.child.name
        record.childBirthDate = plan.child.birthDate
        record.conditionRaw = plan.child.condition.rawValue
        record.careTeamName = plan.child.careTeamName
        record.careTeamPhone = plan.child.careTeamPhone
        record.childHeightCM = plan.child.heightCM
        record.childWeightKG = plan.child.weightKG
        record.childPhoto = plan.child.photo
        record.preferencesData = try JSONEncoder().encode(plan.preferences)
        record.lastVisit = plan.lastVisit
        record.nextVisit = plan.nextVisit
        record.reminderTimes = plan.reminderTimes
        if plan.plans != storedPlans {
            for version in try context.fetch(FetchDescriptor<PlanVersionRecord>()) {
                context.delete(version)
            }
            for version in plan.plans.versions {
                context.insert(Self.record(from: version))
            }
            storedPlans = plan.plans
        }
        record.baselineRecordedAt = plan.baseline.recordedAt
        record.baselineHeartRate = plan.baseline.heartRate
        record.baselineSource = plan.baseline.source
        record.baselineDeviceRaw = plan.baseline.device.rawValue
        let baseline = BaselineStamp(plan.baseline)
        if baseline != storedBaseline {
            record.baselineSignal = try plan.baseline.recording.map { try ECGSignalCoder.encode($0) }
            storedBaseline = baseline
        }
        record.hasCompletedSetup = plan.hasCompletedSetup
        record.preferredDeviceRaw = plan.preferredDevice.rawValue
        record.completedRecordings = completed
        record.snoozedUntil = plan.snoozedUntil
        record.failedPINAttempts = plan.failedPINAttempts
        record.pinLockedUntil = plan.pinLockedUntil
    }

    // MARK: Baselines and analyses

    func loadBaselines() throws -> [PatientBaselineVersion] {
        try context.fetch(FetchDescriptor<SchemaV4.BaselineVersionRecord>(sortBy: [SortDescriptor(\.createdAt)]))
            .map { try PropertyListDecoder().decode(PatientBaselineVersion.self, from: $0.payload) }
    }

    func loadAnalyses() throws -> [ECGAnalysisAttempt] {
        try context.fetch(FetchDescriptor<SchemaV4.AnalysisAttemptRecord>(sortBy: [SortDescriptor(\.requestedAt, order: .reverse)]))
            .map { try PropertyListDecoder().decode(ECGAnalysisAttempt.self, from: $0.payload) }
    }

    func addBaseline(_ baseline: PatientBaselineVersion, plan: SavedPlan) throws {
        try insertBaselineRecord(baseline)
        try writePlan(plan)
        try context.save()
    }

    func saveAnalysis(_ attempt: ECGAnalysisAttempt) throws {
        try upsertAnalysisRecord(attempt)
        try context.save()
    }

    private func encoded<T: Encodable>(_ value: T) throws -> Data {
        let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
        return try encoder.encode(value)
    }

    private func insertBaselineRecord(_ baseline: PatientBaselineVersion) throws {
        context.insert(SchemaV4.BaselineVersionRecord(id: baseline.id, createdAt: baseline.createdAt, payload: try encoded(baseline)))
    }

    private func upsertAnalysisRecord(_ attempt: ECGAnalysisAttempt) throws {
        let id = attempt.id
        let query = FetchDescriptor<SchemaV4.AnalysisAttemptRecord>(predicate: #Predicate { $0.id == id })
        if let row = try context.fetch(query).first { row.payload = try encoded(attempt) }
        else { context.insert(SchemaV4.AnalysisAttemptRecord(id: id, recordingID: attempt.recordingID,
                    requestedAt: attempt.requestedAt, payload: try encoded(attempt))) }
    }

    // MARK: Entries

    /// Newest first. Signals stay on disk until asked for. Throws when the saved data can't be read.
    func loadEntries() throws -> [RecordingEntry] {
        let descriptor = FetchDescriptor<RecordingRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        return try context.fetch(descriptor).map(Self.entry(from:))
    }

    func insert(_ entry: RecordingEntry, recording: ECGRecording?) throws {
        try insertRecord(entry, recording: recording)
        try context.save()
    }

    /// Metadata only. The stored signal stays as it is.
    func update(_ entry: RecordingEntry) throws {
        guard let record = try fetchRecord(id: entry.id) else { return }
        record.patientID = entry.patientID
        record.date = entry.date
        record.duration = entry.duration
        record.statusRaw = entry.status.rawValue
        record.heartRate = entry.heartRate
        record.reasons = entry.reasons
        record.notes = entry.notes
        record.symptomsRaw = entry.symptoms.map(\.rawValue).sorted()
        record.deviceRaw = entry.device.rawValue
        record.analyzerVersion = entry.analyzerVersion
        record.originRaw = entry.origin.rawValue
        record.contextRaw = entry.context.rawValue
        record.diaryEntryID = entry.diaryEntryID
        try context.save()
    }

    func recording(for id: UUID) -> ECGRecording? {
        guard let data = (try? fetchRecord(id: id))?.signal else { return nil }
        return try? ECGSignalCoder.decode(data)
    }

    /// One stored signal, read through a context of its own so it can run off the main actor.
    /// `nil` when the recording has no signal or it can't be decoded; throws when the data can't be read.
    nonisolated static func recording(for id: UUID, in container: ModelContainer) throws -> ECGRecording? {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<SchemaV4.RecordingRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let data = try context.fetch(descriptor).first?.signal else { return nil }
        return try? ECGSignalCoder.decode(data)
    }

    func replaceAll(
        plan: SavedPlan,
        history: [(entry: RecordingEntry, recording: ECGRecording?)],
        diary: [DiaryEntry] = [],
        baselines: [PatientBaselineVersion] = [], analyses: [ECGAnalysisAttempt] = []
    ) throws {
        for record in try context.fetch(FetchDescriptor<RecordingRecord>()) {
            context.delete(record)
        }
        for record in try context.fetch(FetchDescriptor<DiaryEntryRecord>()) {
            context.delete(record)
        }
        for row in try context.fetch(FetchDescriptor<SchemaV4.BaselineVersionRecord>()) { context.delete(row) }
        for row in try context.fetch(FetchDescriptor<SchemaV4.AnalysisAttemptRecord>()) { context.delete(row) }
        for baseline in baselines { try insertBaselineRecord(baseline) }
        for attempt in analyses { try upsertAnalysisRecord(attempt) }
        try writePlan(plan)
        for item in history {
            try insertRecord(item.entry, recording: item.recording)
        }
        for entry in diary {
            context.insert(Self.record(from: entry))
        }
        try context.save()
    }

    // MARK: Diary

    /// Newest first, by when the sign started. Throws when the saved data can't be read.
    func loadDiary() throws -> [DiaryEntry] {
        let descriptor = FetchDescriptor<DiaryEntryRecord>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        return try context.fetch(descriptor).map(Self.diaryEntry(from:))
    }

    func insertDiary(_ entry: DiaryEntry) throws {
        context.insert(Self.record(from: entry))
        try context.save()
    }

    func updateDiary(_ entry: DiaryEntry) throws {
        guard let record = try fetchDiaryRecord(id: entry.id) else { return }
        Self.write(entry, to: record)
        try context.save()
    }

    /// A single save keeps the symptom entry and recording metadata linked, without changing the signal.
    func saveSymptoms(_ entry: DiaryEntry, forRecording id: UUID) throws {
        guard let recording = try fetchRecord(id: id) else { throw CocoaError(.fileNoSuchFile) }
        do {
            if let existing = try fetchDiaryRecord(id: entry.id) {
                Self.write(entry, to: existing)
            } else {
                context.insert(Self.record(from: entry))
            }
            recording.symptomsRaw = entry.signs.map(\.rawValue).sorted()
            recording.notes = entry.text
            recording.diaryEntryID = entry.id
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Removes the entry, and the link to it from the recording made during it.
    func deleteDiary(id: UUID) throws {
        if let record = try fetchDiaryRecord(id: id) {
            context.delete(record)
        }
        let linked: UUID? = id
        let recordings = FetchDescriptor<RecordingRecord>(predicate: #Predicate { $0.diaryEntryID == linked })
        for recording in try context.fetch(recordings) {
            recording.diaryEntryID = nil
        }
        try context.save()
    }

    /// Removes the recording, with its signal. A noted sign that pointed at it just loses the link.
    func deleteRecording(id: UUID) throws {
        let attempts = FetchDescriptor<SchemaV4.AnalysisAttemptRecord>(predicate: #Predicate { $0.recordingID == id })
        for row in try context.fetch(attempts) { context.delete(row) }
        if let record = try fetchRecord(id: id) {
            context.delete(record)
        }
        let linked: UUID? = id
        let entries = FetchDescriptor<DiaryEntryRecord>(predicate: #Predicate { $0.recordingID == linked })
        for entry in try context.fetch(entries) {
            entry.recordingID = nil
        }
        try context.save()
    }

    // MARK: Helpers

    private func fetchRecord(id: UUID) throws -> RecordingRecord? {
        var descriptor = FetchDescriptor<RecordingRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchDiaryRecord(id: UUID) throws -> DiaryEntryRecord? {
        var descriptor = FetchDescriptor<DiaryEntryRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func insertRecord(_ entry: RecordingEntry, recording: ECGRecording?) throws {
        let signal = try recording.map { try ECGSignalCoder.encode($0) }
        let row = RecordingRecord(
            id: entry.id,
            date: entry.date,
            duration: entry.duration,
            statusRaw: entry.status.rawValue,
            heartRate: entry.heartRate,
            reasons: entry.reasons,
            notes: entry.notes,
            symptomsRaw: entry.symptoms.map(\.rawValue).sorted(),
            deviceRaw: entry.device.rawValue,
            analyzerVersion: entry.analyzerVersion,
            contextRaw: entry.context.rawValue,
            diaryEntryID: entry.diaryEntryID,
            signal: signal
        )
        row.patientID = entry.patientID
        row.originRaw = entry.origin.rawValue
        context.insert(row)
    }

    private static func entry(from record: RecordingRecord) -> RecordingEntry {
        RecordingEntry(
            id: record.id,
            patientID: record.patientID,
            date: record.date,
            duration: record.duration,
            status: RecordingStatus(rawValue: record.statusRaw) ?? .unsure,
            heartRate: record.heartRate,
            reasons: record.reasons,
            notes: record.notes,
            symptoms: Set(record.symptomsRaw.compactMap(Symptom.init(rawValue:))),
            device: RecordingDevice(rawValue: record.deviceRaw) ?? .vest,
            analyzerVersion: record.analyzerVersion,
            // Old "duringSigns" rows read as normal recordings.
            context: .scheduled,
            diaryEntryID: record.diaryEntryID,
            origin: RecordingOrigin(rawValue: record.originRaw) ?? .unknown
        )
    }

    /// Unknown signs and activities from other versions are dropped, with the highlights that point at them.
    private static func diaryEntry(from record: DiaryEntryRecord) -> DiaryEntry {
        let highlights = zip(record.highlightQuotes, record.highlightSignsRaw).compactMap { quote, signRaw in
            Symptom(rawValue: signRaw).map { DiaryHighlight(quote: quote, sign: $0) }
        }
        return DiaryEntry(
            id: record.id,
            startedAt: record.startedAt,
            wasOngoing: record.wasOngoing,
            loggedAt: record.loggedAt,
            signs: Set(record.signsRaw.compactMap(Symptom.init(rawValue:))),
            activity: record.activityRaw.flatMap(DiaryActivity.init(rawValue:)),
            text: record.text,
            isSpoken: record.isSpoken,
            highlights: highlights,
            recordingID: record.recordingID,
            medicine: record.medicine,
            entryKind: record.entryKindRaw.flatMap(DiaryEntryKind.init(rawValue:)),
            activityTitle: record.activityTitle, endedAt: record.endedAt
        )
    }

    private static func record(from entry: DiaryEntry) -> DiaryEntryRecord {
        let record = DiaryEntryRecord(
            id: entry.id, startedAt: entry.startedAt, wasOngoing: entry.wasOngoing, loggedAt: entry.loggedAt,
            signsRaw: [], activityRaw: nil, text: "", isSpoken: false,
            highlightQuotes: [], highlightSignsRaw: [], recordingID: nil
        )
        write(entry, to: record)
        return record
    }

    private static func write(_ entry: DiaryEntry, to record: DiaryEntryRecord) {
        record.startedAt = entry.startedAt
        record.wasOngoing = entry.wasOngoing
        record.loggedAt = entry.loggedAt
        record.signsRaw = entry.signs.map(\.rawValue).sorted()
        record.activityRaw = entry.activity?.rawValue
        record.text = entry.text
        record.isSpoken = entry.isSpoken
        record.highlightQuotes = entry.highlights.map(\.quote)
        record.highlightSignsRaw = entry.highlights.map(\.sign.rawValue)
        record.recordingID = entry.recordingID
        record.medicine = entry.medicine
        record.entryKindRaw = entry.entryKind?.rawValue
        record.activityTitle = entry.activityTitle
        record.endedAt = entry.endedAt
    }

    private static func plan(from record: PlanVersionRecord) -> RecordingPlan {
        let days: PlanDays = switch record.daysRaw {
        case "everyOtherDay": .everyOtherDay
        case "weekdays": .weekdays(Set(record.weekdays))
        case "timesPerWeek": .timesPerWeek(record.timesPerWeek)
        case "timesPerMonth": .timesPerMonth(record.timesPerWeek)
        default: .everyDay
        }
        return RecordingPlan(
            effectiveFrom: record.effectiveFrom,
            until: record.until,
            days: days,
            perDay: record.perDay,
            timing: record.timingRaw == "setTimes" ? .setTimes(record.setTimes) : .atRest,
            durationMinutes: record.durationMinutes,
            position: RecordingPosition(rawValue: record.positionRaw) ?? .lyingOnBack
        )
    }

    private static func record(from plan: RecordingPlan) -> PlanVersionRecord {
        var weekdays: [Int] = []
        var timesPerWeek = 0
        let daysRaw: String
        switch plan.days {
        case .everyDay:
            daysRaw = "everyDay"
        case .everyOtherDay:
            daysRaw = "everyOtherDay"
        case .weekdays(let days):
            daysRaw = "weekdays"
            weekdays = days.sorted()
        case .timesPerWeek(let count):
            daysRaw = "timesPerWeek"
            timesPerWeek = count
        case .timesPerMonth(let count):
            daysRaw = "timesPerMonth"
            timesPerWeek = count
        }
        let (timingRaw, setTimes): (String, [Date]) = switch plan.timing {
        case .atRest: ("atRest", [])
        case .setTimes(let times): ("setTimes", times)
        }
        return PlanVersionRecord(
            effectiveFrom: plan.effectiveFrom,
            until: plan.until,
            daysRaw: daysRaw,
            weekdays: weekdays,
            timesPerWeek: timesPerWeek,
            perDay: plan.perDay,
            timingRaw: timingRaw,
            setTimes: setTimes,
            durationMinutes: plan.durationMinutes,
            positionRaw: plan.position.rawValue
        )
    }
}
