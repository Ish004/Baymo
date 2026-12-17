import Foundation
import Testing
@testable import ECG

@MainActor
struct ECGDatabaseTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ECGDatabaseTests-\(UUID())", isDirectory: true)
            .appendingPathComponent("test.store")
    }

    private func cleanUp(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func time(_ hour: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: testStart)!
    }

    private func plan(recording: ECGRecording? = nil) -> SavedPlan {
        let start = Calendar.current.startOfDay(for: testStart)
        let until = Calendar.current.date(byAdding: .day, value: 14, to: start)!
        return SavedPlan(
            child: ChildProfile(
                name: "Ish",
                birthDate: Date(timeIntervalSince1970: 500_000_000),
                condition: .tetralogyOfFallot,
                careTeamName: "Dr Rao",
                careTeamPhone: "555 0100"
            ),
            baseline: Baseline(
                recordedAt: testStart,
                heartRate: 104,
                source: "Clinic",
                device: .vest,
                recording: recording
            ),
            plans: PlanHistory([RecordingPlan(
                effectiveFrom: start,
                until: until,
                days: .everyDay,
                perDay: 2,
                timing: .setTimes([time(8), time(18)]),
                durationMinutes: 5,
                position: .sitting
            )]),
            lastVisit: start,
            nextVisit: until,
            reminderTimes: [time(7), time(16)],
            hasCompletedSetup: true,
            preferredDevice: .vest,
            completedRecordings: [.vest: 2],
            snoozedUntil: testStart.addingTimeInterval(3600),
            failedPINAttempts: 3,
            pinLockedUntil: nil
        )
    }

    private func entry(daysAgo: Int, status: RecordingStatus = .noChange) -> RecordingEntry {
        RecordingEntry(
            date: testStart.addingTimeInterval(Double(-daysAgo) * 86_400),
            duration: 300,
            status: status,
            heartRate: 98,
            reasons: ["Steady rhythm"],
            notes: "",
            symptoms: [],
            device: .vest,
            analyzerVersion: "Prototype rules 0.2"
        )
    }

    @Test func aPlanSurvivesReopening() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let vest = syntheticVest(heartRate: 104)
        let saved = plan(recording: vest)
        do {
            let db = try ECGDatabase.onDisk(at: url)
            try db.savePlan(saved)
        }
        let loaded = try #require(try ECGDatabase.onDisk(at: url).loadPlan())
        #expect(loaded.child.name == "Ish")
        #expect(loaded.plans == saved.plans)
        #expect(loaded.lastVisit == saved.lastVisit)
        #expect(loaded.nextVisit == saved.nextVisit)
        #expect(loaded.reminderTimes == saved.reminderTimes)
        #expect(loaded.baseline.recording == vest)
        #expect(loaded.baseline.heartRate == 104)
        #expect(loaded.completedRecordings[.vest] == 2)
        #expect(loaded.failedPINAttempts == 3)
        #expect(loaded.snoozedUntil == saved.snoozedUntil)
    }

    @Test func entriesSurviveReopeningNewestFirst() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let yesterday = entry(daysAgo: 1, status: .unsure)
        var today = entry(daysAgo: 0)
        let todayRecording = syntheticVest(heartRate: 90)
        do {
            let db = try ECGDatabase.onDisk(at: url)
            try db.insert(yesterday, recording: syntheticVest(heartRate: 80))
            try db.insert(today, recording: todayRecording)
            today.notes = "slept badly"
            today.symptoms = [.breathing, .tiresQuickly]
            try db.update(today)
        }
        let db = try ECGDatabase.onDisk(at: url)
        let entries = try db.loadEntries()
        #expect(entries.map(\.id) == [today.id, yesterday.id])
        #expect(entries[0].notes == "slept badly")
        #expect(entries[0].symptoms == [.breathing, .tiresQuickly])
        #expect(entries[0].status == .noChange)
        #expect(entries[1].status == .unsure)
        #expect(entries[0].analyzerVersion == "Prototype rules 0.2")
        #expect(entries[0].device == .vest)
        #expect(db.recording(for: today.id) == todayRecording)
    }

    @Test func aWriteIsOnDiskWithoutAnotherSave() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let db = try ECGDatabase.onDisk(at: url)
        let e = entry(daysAgo: 0)
        try db.insert(e, recording: nil)
        let other = try ECGDatabase.onDisk(at: url)
        #expect(try other.loadEntries().map(\.id) == [e.id])
        _ = db
    }

    @Test func replaceAllRemovesOldEntries() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let db = try ECGDatabase.onDisk(at: url)
        try db.insert(entry(daysAgo: 3), recording: nil)
        try db.insert(entry(daysAgo: 2), recording: nil)
        let fresh = [entry(daysAgo: 0), entry(daysAgo: 1), entry(daysAgo: 2)]
        try db.replaceAll(plan: plan(), history: fresh.map { (entry: $0, recording: syntheticVest()) })
        let reopened = try ECGDatabase.onDisk(at: url)
        #expect(Set(try reopened.loadEntries().map(\.id)) == Set(fresh.map(\.id)))
        #expect(try reopened.loadEntries().count == 3)
        #expect(try reopened.loadPlan()?.child.name == "Ish")
    }

    @Test func aCorruptStoreFailsToOpen() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not a store".utf8).write(to: url)
        #expect(throws: (any Error).self) { try ECGDatabase.onDisk(at: url) }
    }

    @Test func inMemoryDatabasesAreSeparate() throws {
        let first = ECGDatabase.inMemory()
        try first.insert(entry(daysAgo: 0), recording: nil)
        #expect(try first.loadEntries().count == 1)
        #expect(try ECGDatabase.inMemory().loadEntries().isEmpty)
    }

    @Test func keychainPINRoundTrips() {
        let service = "ECGTests.\(UUID())"
        let store = KeychainPINStore(service: service)
        defer { store.writePIN(nil) }
        store.writePIN("2468")
        #expect(KeychainPINStore(service: service).readPIN() == "2468")
        store.writePIN("1357")
        #expect(KeychainPINStore(service: service).readPIN() == "1357", "An existing PIN is updated in place")
        store.writePIN(nil)
        #expect(store.readPIN() == nil)
    }

    @Test func savingThePlanUpdatesABaselineWhenItsRecordingIdentityChanges() throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let original = syntheticVest(heartRate: 104)
        let db = try ECGDatabase.onDisk(at: url)
        var saved = plan(recording: original)
        try db.savePlan(saved)

        // A replacement signal can have the same timestamp and length. Its ID must still trigger a write.
        saved.child.name = "Ish Hidayat"
        let replacement = syntheticVest(heartRate: 140)
        saved.baseline.recording = replacement
        try db.savePlan(saved)
        var loaded = try #require(try ECGDatabase.onDisk(at: url).loadPlan())
        #expect(loaded.child.name == "Ish Hidayat")
        #expect(loaded.baseline.recording?.id == replacement.id)
        #expect(loaded.baseline.recording?.channels == replacement.channels)

        // A new baseline is written.
        var newer = syntheticVest(heartRate: 120)
        newer.startDate = testStart.addingTimeInterval(86_400)
        saved.baseline = Baseline(recordedAt: newer.startDate, heartRate: 120, source: "Clinic", device: .vest, recording: newer)
        try db.savePlan(saved)
        loaded = try #require(try ECGDatabase.onDisk(at: url).loadPlan())
        #expect(loaded.baseline.recording == newer)
        #expect(loaded.baseline.heartRate == 120)
    }
}
