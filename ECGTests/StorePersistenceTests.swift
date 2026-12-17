import Foundation
import SwiftData
import Testing
@testable import ECG

@MainActor
struct StorePersistenceTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "ECGStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "ECG.store")
    }

    private func cleanUp(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    @Test func postRecordingSymptomsSaveTogetherAndReopenWithoutDuplicates() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
        let recording = DemoData.entry(status: .notAnalyzed, date: .now, duration: 300, baselineHeartRate: 104)
        let signal = syntheticVest()
        store.save(recording, recording: signal)
        var draft = NoteSignDraft(now: .now.addingTimeInterval(-60))
        draft.signs = [.tiresQuickly]
        draft.text = "Rested after school"
        // Merely editing a draft does not mutate either store.
        #expect(store.diary.isEmpty)
        #expect(store.recordings.first?.symptoms.isEmpty == true)
        let saved = try #require(store.saveSymptoms(draft, forRecording: recording.id))
        draft.signs = [.racingHeart]
        draft.text = "Updated note"
        draft.isOngoing = false
        let edited = try #require(store.saveSymptoms(draft, forRecording: recording.id))
        #expect(edited.id == saved.id)
        #expect(store.diary.count == 1)
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.diary.count == 1)
        #expect(reopened.diary.first?.recordingID == recording.id)
        #expect(reopened.diary.first?.text == "Updated note")
        #expect(reopened.diary.first?.wasOngoing == false)
        #expect(reopened.recordings.first?.diaryEntryID == saved.id)
        #expect(reopened.recordings.first?.symptoms == [.racingHeart])
        #expect(reopened.recordings.first?.notes == "Updated note")
        #expect(reopened.recordings.first?.context == recording.context)
        #expect(reopened.recording(for: recording.id) == signal)
    }

    @Test func aRecordingSurvivesRelaunch() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let entry = DemoData.entry(status: .noChange, date: .now, duration: 300, baselineHeartRate: 104)
        let vest = syntheticVest()
        do {
            let store1 = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
            store1.child.name = "Ish"
            store1.preferences.careDoctorName = "Test doctor"
            store1.save(entry, recording: vest)
            store1.updateRecording(entry.id) { $0.notes = "slept badly" }
        }
        let store2 = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(store2.child.name == "Ish")
        #expect(store2.preferences.careDoctorName == "Test doctor")
        #expect(store2.recordings.map(\.id) == [entry.id])
        #expect(store2.recordings.first?.notes == "slept badly")
        #expect(store2.recording(for: entry.id) == vest)
        #expect(store2.completedRecordings[.vest] == 1)
    }

    @Test func noSavedDataStartsAtTheFirstVisit() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let store = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(!store.hasCompletedSetup)
        #expect(store.child.name.isEmpty)
        #expect(store.recordings.isEmpty)
    }

    @Test func resetReplacesSavedData() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        do {
            let store1 = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
            store1.save(DemoData.entry(status: .noChange, date: .now, duration: 300, baselineHeartRate: 104), recording: syntheticVest())
            store1.reset(to: .demo)
        }
        let store2 = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(store2.recordings.count == DemoData.history().count)
        #expect(store2.child.name == "Rakha Wijaya")
        #expect(store2.recordings.allSatisfy { store2.recording(for: $0.id) != nil })
    }

    @Test func doctorPINLivesInThePINStore() {
        let pinStore = InMemoryPINStore()
        let store = DemoStore(start: .firstVisit, pinStore: pinStore)
        store.doctorPIN = "2468"
        #expect(pinStore.readPIN() == "2468")

        let second = DemoStore(start: nil, pinStore: pinStore)
        #expect(second.doctorPIN == "2468")
        #expect(second.verifyPIN("2468") == .correct)

        second.reset(to: .demo)
        #expect(second.doctorPIN == "1234")
        #expect(pinStore.readPIN() == nil)
    }

    @Test func launchFallsBackToMemoryWhenTheStoreCannotOpen() {
        let store = DemoStore.makeForLaunch(
            arguments: [], environment: [:], keepsData: true, pinStore: InMemoryPINStore(),
            openDatabase: { throw CocoaError(.fileReadCorruptFile) }
        )
        #expect(store.storageProblem == .couldNotOpen)
        #expect(!store.hasCompletedSetup)
    }

    @Test func uiTestingNeverOpensTheDisk() {
        let store = DemoStore.makeForLaunch(
            arguments: ["-uiTesting", "-skipSetup"],
            environment: [:],
            pinStore: InMemoryPINStore(),
            openDatabase: {
                Issue.record("disk opened")
                throw CocoaError(.fileNoSuchFile)
            }
        )
        #expect(store.hasCompletedSetup)
        #expect(store.storageProblem == nil)
    }

    @Test func hostedUnitTestsNeverOpenTheDisk() {
        let pinStore = InMemoryPINStore(pin: "2468")
        let store = DemoStore.makeForLaunch(
            arguments: [],
            environment: ["XCTestConfigurationFilePath": "/x"],
            pinStore: pinStore,
            openDatabase: {
                Issue.record("disk opened")
                throw CocoaError(.fileNoSuchFile)
            }
        )
        #expect(store.storageProblem == nil)
        #expect(!store.hasCompletedSetup)
        #expect(store.doctorPIN == DemoData.doctorPIN, "The launch PIN store is not read either")
        #expect(pinStore.readPIN() == "2468", "nor written")
    }

    @Test func withoutKeepingDataEveryLaunchStartsAtTheDemoInMemory() {
        let pinStore = InMemoryPINStore(pin: "2468")
        let store = DemoStore.makeForLaunch(
            arguments: [],
            environment: [:],
            keepsData: false,
            pinStore: pinStore,
            openDatabase: {
                Issue.record("disk opened")
                throw CocoaError(.fileNoSuchFile)
            }
        )
        #expect(store.hasCompletedSetup)
        #expect(store.child.name == "Rakha Wijaya")
        #expect(!store.recordings.isEmpty)
        #expect(store.storageProblem == nil)
        #expect(pinStore.readPIN() == "2468", "The saved PIN is left as it was")
    }

    @Test func recordingsWithoutAPlanAreKept() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let entry = DemoData.entry(status: .noChange, date: .now, duration: 300, baselineHeartRate: 104)
        let vest = syntheticVest()
        try ECGDatabase.onDisk(at: url).insert(entry, recording: vest)

        let store = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(store.recordings.map(\.id) == [entry.id])
        #expect(!store.hasCompletedSetup)
        #expect(store.storageProblem == nil)

        let reopened = try ECGDatabase.onDisk(at: url)
        #expect(try reopened.loadEntries().map(\.id) == [entry.id])
        #expect(reopened.recording(for: entry.id) == vest)
        #expect(try reopened.loadPlan()?.hasCompletedSetup == false, "A first-visit plan is saved next to the recordings")
    }

    @Test func aFailedWriteIsReported() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        _ = try ECGDatabase.onDisk(at: url)
        // A real store that refuses writes, as a full disk would.
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV4.self),
            migrationPlan: ECGMigrationPlan.self,
            configurations: ModelConfiguration(url: url, allowsSave: false, cloudKitDatabase: .none)
        )
        let store = DemoStore(start: .firstVisit, database: ECGDatabase(container: container))
        #expect(store.storageProblem == .couldNotSave)

        store.child.name = "Ish"
        #expect(store.child.name == "Ish", "The change stays in memory")
        #expect(store.storageProblem == .couldNotSave)
    }

    @Test func retryingOpensTheSavedDataOnceItCan() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        do {
            let saved = DemoStore(start: .demo, database: try .onDisk(at: url))
            saved.child.name = "Ish"
        }
        var attempts = 0
        let store = DemoStore.makeForLaunch(
            arguments: [], environment: [:], keepsData: true, pinStore: InMemoryPINStore(),
            openDatabase: {
                attempts += 1
                if attempts == 1 { throw CocoaError(.fileReadNoPermission) }
                return try .onDisk(at: url)
            }
        )
        #expect(store.storageProblem == .couldNotOpen)
        #expect(store.child.name.isEmpty)

        store.retryOpeningStorage()
        #expect(attempts == 2)
        #expect(store.storageProblem == nil)
        #expect(store.child.name == "Ish")
        #expect(store.recordings.count == DemoData.history().count)
        #expect(store.recordings.allSatisfy { store.recording(for: $0.id) != nil })

        store.retryOpeningStorage()
        #expect(attempts == 2, "Once open, retrying does nothing")

        store.child.name = "Ish Hidayat"
        #expect(try ECGDatabase.onDisk(at: url).loadPlan()?.child.name == "Ish Hidayat", "Changes go to the disk from now on")
    }

    @Test func launchingBeforeTheFirstUnlockWaitsToOpen() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        var attempts = 0
        let store = DemoStore.makeForLaunch(
            arguments: [], environment: [:], keepsData: true, isProtectedDataAvailable: false, pinStore: InMemoryPINStore(),
            openDatabase: {
                attempts += 1
                return try .onDisk(at: url)
            }
        )
        #expect(attempts == 0, "The store isn't touched while protected data is unavailable")
        #expect(store.storageProblem == .couldNotOpen)
        store.child.name = "Ish"

        store.retryOpeningStorage()
        #expect(attempts == 1)
        #expect(store.storageProblem == nil)
        #expect(store.child.name == "Ish", "Nothing was saved yet, so this session becomes the saved data")
        #expect(try ECGDatabase.onDisk(at: url).loadPlan()?.child.name == "Ish")
    }
}
