import Foundation
import SwiftData
import UserNotifications
import Testing
@testable import ECG

@MainActor
struct OfflineAppTests {
    private func location() -> URL {
        URL.temporaryDirectory.appending(path: "OfflineTests-\(UUID().uuidString)").appending(path: "ECG.store")
    }

    @Test func journalReminderOpensJournalAndRespectsSettings() {
        let delegate = AppDelegate()
        delegate.store.reset(to: .demo)
        delegate.store.preferences.remindersEnabled = true
        delegate.store.preferences.journalRemindersEnabled = true
        delegate.handleReminder(action: UNNotificationDefaultActionIdentifier, requestID: "journal.daily")
        #expect(delegate.store.pendingJournalStart)
        #expect(!delegate.store.pendingRecordingStart)
        delegate.store.pendingJournalStart = false
        delegate.handleReminder(action: UNNotificationDismissActionIdentifier, requestID: "journal.daily")
        #expect(!delegate.store.pendingJournalStart)
        delegate.store.preferences.journalRemindersEnabled = false
        delegate.handleReminder(action: UNNotificationDefaultActionIdentifier, requestID: "journal.daily")
        #expect(!delegate.store.pendingJournalStart)
        #expect(!delegate.store.pendingRecordingStart)
        delegate.store.pendingJournalStart = true
        delegate.store.reset(to: .firstVisit)
        #expect(!delegate.store.pendingJournalStart)
    }

    @Test func demoLaunchCannotOpenOrReplaceTheRealDatabase() {
        var opened = false
        let store = DemoStore.makeForLaunch(arguments: ["-skipSetup"], environment: [:], pinStore: InMemoryPINStore(), openDatabase: {
            opened = true
            return .inMemory()
        })
        #expect(!opened)
        #expect(store.allowsDemoControls)
        let regular = DemoStore.makeForLaunch(arguments: [], environment: [:], pinStore: InMemoryPINStore(), openDatabase: { .inMemory() })
        #expect(!regular.allowsDemoControls)
    }

    @Test func oldReminderCannotReopenAnOptedOutOrDeletedProfile() {
        let delegate = AppDelegate()
        delegate.store.reset(to: .firstVisit)
        delegate.store.child.name = "Ari"
        delegate.store.completeSetup()
        delegate.handleReminder(action: ReminderScheduler.startActionID)
        #expect(!delegate.store.pendingRecordingStart)
        delegate.store.preferences.remindersEnabled = true
        delegate.handleReminder(action: ReminderScheduler.startActionID)
        #expect(delegate.store.pendingRecordingStart)
        delegate.store.reset(to: .firstVisit)
        delegate.handleReminder(action: ReminderScheduler.startActionID)
        #expect(!delegate.store.pendingRecordingStart)
    }

    @Test func normalLaunchPersistsWithoutAnOptInFlag() throws {
        let url = location()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            let store = DemoStore.makeForLaunch(arguments: [], environment: [:], pinStore: InMemoryPINStore(), openDatabase: { try .onDisk(at: url) })
            #expect(store.child.name.isEmpty)
            #expect(store.recordings.isEmpty)
            store.child.name = "Ari"
            store.preferences.setupStep = 2
            store.preferences.onboardingPage = "profileReady"
        }
        let reopened = DemoStore.makeForLaunch(arguments: [], environment: [:], pinStore: InMemoryPINStore(), openDatabase: { try .onDisk(at: url) })
        #expect(reopened.child.name == "Ari")
        #expect(reopened.preferences.setupStep == 2)
        #expect(reopened.preferences.onboardingPage == "profileReady")
        #expect(reopened.analyzer is CaptureOnlyAnalyzer)
    }

    @Test func profileActivitiesSettingsAndSignalsSurviveReopening() throws {
        let url = location()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let now = Date.now
        var signal = syntheticVest()
        signal.origin = .simulated
        let entry = RecordingEntry(date: now, duration: signal.duration, status: .notAnalyzed, heartRate: 0, reasons: [], notes: "Original note", symptoms: [], device: .vest, origin: .simulated)
        let activity = DiaryEntry(startedAt: now.addingTimeInterval(-3600), wasOngoing: false, loggedAt: now, signs: [.tiresQuickly], text: "Football", isSpoken: false, highlights: [], entryKind: .activity, activityTitle: "Sport", endedAt: now)
        do {
            let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
            store.child.name = "Ari"
            store.child.heightCM = 105
            store.child.weightKG = 18
            store.child.photo = Data([1, 2, 3])
            store.preferences.privacyAcceptedAt = now
            store.preferences.remindersEnabled = true
            store.preferences.testRecordingSeconds = 60
            store.preferences.journalReminderMinutes = 1290
            store.preferences.journalRemindersEnabled = true
            store.preferences.emergencyContactPhone = "+621234567"
            store.preferences.customActivities = ["Music"]
            #expect(store.preferences.darkMode == nil)
            store.preferences.darkMode = true
            store.completeSetup()
            store.save(entry, recording: signal)
            store.addDiaryEntry(activity)
            store.updateDiaryEntry(activity.id) { $0.text = "Football after school" }
        }
        let store = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(store.hasCompletedSetup)
        #expect(store.child.heightCM == 105 && store.child.weightKG == 18)
        #expect(store.child.photo == Data([1, 2, 3]))
        #expect(store.preferences.remindersEnabled)
        #expect(store.preferences.testRecordingSeconds == 60)
        #expect(store.preferences.journalReminderMinutes == 1290)
        #expect(store.preferences.journalRemindersEnabled == true)
        #expect(store.preferences.customActivities?.contains("Music") == true)
        #expect(store.preferences.emergencyContactPhone == "+621234567")
        #expect(store.preferences.darkMode == true)
        #expect(store.recordings.first?.status == .notAnalyzed)
        #expect(store.recordings.first?.origin == .simulated)
        #expect(store.recording(for: entry.id) == signal)
        #expect(store.diary.first?.kind == .activity)
        #expect(store.diary.first?.endedAt == now)
        #expect(store.diary.first?.text == "Football after school")
        #expect(HistoryFilter.journal.includes(.diary(store.diary[0])))
        #expect(HistoryFilter.symptoms.includes(.diary(store.diary[0])))
        #expect(!HistoryFilter.ecg.includes(.diary(store.diary[0])))
    }

    @Test func captureNeedsNoBaselineAndNeverProducesAClinicalResult() async throws {
        let store = DemoStore(start: .firstVisit)
        store.isUITesting = true
        store.usesTestVestFixture = true
        store.preferences.demoResult = .savedOnly
        let flow = RecordingFlow()
        flow.start(with: .vest, store: store, guided: false)
        let source = try #require(flow.source as? SimulatedVestSource)
        try await source.startRecording(duration: .seconds(3))
        let outcome = await FinishedRecordingCheck.run(flow: flow, store: store)
        guard case .passed(let result) = outcome else { Issue.record("Capture failed"); return }
        #expect(result.status == .notAnalyzed)
        #expect(result.duration == 3)
        #expect(result.recording?.origin == .simulated)
        #expect(result.reasons.isEmpty)
        flow.finish(with: result, store: store)
        flow.finish(with: result, store: store)
        #expect(store.recordings.count == 1)
        #expect(store.recording(for: store.recordings[0].id) != nil)
        #expect(!store.recordings[0].status.needsDoctor)
        let day = store.planDay(.now, now: .now)
        let savedSlot = try #require((day.checks + day.extras).first { if case .done = $0.state { true } else { false } })
        #expect(savedSlot.state == .done(changed: false, entryID: store.recordings[0].id))
        let summary = VisitSummary.make(since: store.lastVisit, through: .now, plans: store.plans, reminderTimes: store.reminderTimes, recordings: store.recordings, diary: [])
        #expect(summary.changes == 0)
        await source.cancelRecording()
    }

    @Test func recordingFromASymptomKeepsItsLinkAfterRelaunchAndDeletion() throws {
        let url = location()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let sign = DiaryEntry(startedAt: .now, wasOngoing: true, loggedAt: .now, signs: [.tiresQuickly], text: "After school", isSpoken: false, highlights: [], entryKind: .symptom)
        var id: UUID!
        do {
            let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
            store.addDiaryEntry(sign)
            let flow = RecordingFlow(diaryEntryID: sign.id)
            let result = PendingResult(recording: syntheticVest(), analysis: AnalysisResult(status: .notAnalyzed, heartRate: 0, reasons: []), analyzerVersion: "capture-only/1")
            flow.finish(with: result, store: store)
            id = try #require(flow.savedEntryID)
        }
        do {
            let store = DemoStore(start: nil, database: try .onDisk(at: url))
            #expect(store.diary.first?.recordingID == id)
            #expect(store.recordings.first?.diaryEntryID == sign.id)
            store.setSigns([.racingHeart], forRecording: id)
            #expect(store.diary.first?.signs == [.racingHeart])
            store.deleteRecording(id)
        }
        let store = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(store.recordings.isEmpty)
        #expect(store.diary.first?.recordingID == nil)
        #expect(store.diary.first?.signs == [.racingHeart])
    }

    @Test func archiveContainsOriginalSignalsAndJournalWithoutClinicPIN() async throws {
        let store = DemoStore(start: .firstVisit)
        store.child.name = "Ari"
        store.doctorPIN = "9842"
        let signal = syntheticVest()
        let entry = RecordingEntry(date: .now, duration: signal.duration, status: .notAnalyzed, heartRate: 0, reasons: [], notes: "Export me", symptoms: [], device: .vest)
        store.save(entry, recording: signal)
        store.addDiaryEntry(DiaryEntry(startedAt: .now, wasOngoing: false, loggedAt: .now, signs: [], text: "A quiet day", isSpoken: false, highlights: [], entryKind: .journal))
        let url = try await store.exportArchive()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(LocalArchive.self, from: data)
        #expect(archive.profile.child.name == "Ari")
        #expect(archive.recordings.first?.signal?.channels == signal.channels)
        #expect(archive.diary.first?.text == "A quiet day")
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["doctorPIN"] == nil)
        let profile = try #require(json["profile"] as? [String: Any])
        #expect(profile["doctorPIN"] == nil)
    }

    @Test func deleteAllRemovesProfileAndPreferencesFromDisk() throws {
        let url = location()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let pin = InMemoryPINStore()
        do {
            let store = DemoStore(start: .demo, database: try .onDisk(at: url), pinStore: pin)
            store.child.photo = Data([1])
            store.preferences.emergencyContactPhone = "12345"
            store.preferences.remindersEnabled = true
            store.doctorPIN = "8921"
            store.reset(to: .firstVisit)
        }
        let store = DemoStore(start: nil, database: try .onDisk(at: url), pinStore: pin)
        #expect(store.child.name.isEmpty && store.child.photo == nil)
        #expect(store.recordings.isEmpty && store.diary.isEmpty)
        #expect(!store.hasCompletedSetup && !store.preferences.remindersEnabled)
        #expect(store.preferences.emergencyContactPhone.isEmpty)
        #expect(pin.readPIN() == nil)
    }

    @Test func temporaryExportCleanupOnlyRemovesAppOwnedFolders() throws {
        let root = location().deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appending(path: "Baymo-\(UUID().uuidString)")
        let csv = root.appending(path: "ECG Export")
        let unrelated = root.appending(path: "Baymo-not-an-export")
        for url in [archive, csv, unrelated] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        LocalArchive.removeTemporaryExports(in: root)
        #expect(!FileManager.default.fileExists(atPath: archive.path))
        #expect(!FileManager.default.fileExists(atPath: csv.path))
        #expect(FileManager.default.fileExists(atPath: unrelated.path))
    }

    @Test func migrationPreservesV2DataInTheSameFile() throws {
        let url = location()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let id = UUID()
        let signal = syntheticVest()
        do {
            let container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self), configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
            let context = container.mainContext
            context.insert(SchemaV2.CarePlanRecord(childName: "Existing child", childBirthDate: .now, conditionRaw: "other", careTeamName: "Clinic", careTeamPhone: "123", lastVisit: .now, nextVisit: .now, reminderTimes: [], baselineRecordedAt: .now, baselineHeartRate: 0, baselineSource: "", baselineDeviceRaw: "vest", baselineSignal: nil, hasCompletedSetup: true, preferredDeviceRaw: "vest", completedRecordings: [:], snoozedUntil: nil, failedPINAttempts: 0, pinLockedUntil: nil))
            context.insert(SchemaV2.RecordingRecord(id: id, date: .now, duration: signal.duration, statusRaw: "noChange", heartRate: 90, reasons: [], notes: "Keep this", symptomsRaw: [], deviceRaw: "vest", analyzerVersion: "legacy", contextRaw: "scheduled", diaryEntryID: nil, signal: try ECGSignalCoder.encode(signal)))
            try context.save()
        }
        let store = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(store.storageProblem == nil)
        #expect(store.child.name == "Existing child")
        #expect(store.recordings.first?.notes == "Keep this")
        #expect(store.recordings.first?.origin == .unknown)
        #expect(store.recording(for: id)?.channels == signal.channels)
        #expect(store.preferences == AppPreferences())
    }
}
