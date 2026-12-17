import Foundation
import SwiftData
import Testing
@testable import ECG

private actor ControlledAnalysisEngine: SavedECGAnalyzing {
    nonisolated let version = AnalysisEngineVersion(model: "test-fixture/1", preprocessing: "test-preparation/1")
    private(set) var inputs: [ECGAnalysisInput] = []
    var continuation: CheckedContinuation<Void, Never>?
    let waits: Bool
    let fails: Bool
    init(waits: Bool = false, fails: Bool = false) { self.waits = waits; self.fails = fails }
    func analyze(_ input: ECGAnalysisInput) async throws -> ECGAnalysisOutput {
        inputs.append(input)
        if waits { await withCheckedContinuation { continuation = $0 } }
        if fails { throw CocoaError(.fileReadUnknown) }
        return ECGAnalysisOutput(comparison: .inconclusive)
    }
    func finish() { continuation?.resume(); continuation = nil }
}

@MainActor
struct AnalysisWorkflowTests {
    private func location() -> URL { URL.temporaryDirectory.appending(path: "AnalysisTests-\(UUID())").appending(path: "ECG.store") }
    private func signal() -> ECGRecording {
        var signal = syntheticVest(seconds: 2)
        signal.origin = .simulated
        return signal
    }
    private func save(_ store: DemoStore, signal: ECGRecording?, clinicalStatus: RecordingStatus = .notAnalyzed) -> UUID {
        let entry = RecordingEntry(date: .now, duration: signal?.duration ?? 2, status: clinicalStatus, heartRate: 0,
                                   reasons: [], notes: "Keep notes", symptoms: [.racingHeart], device: .vest, origin: .simulated)
        store.save(entry, recording: signal)
        return entry.id
    }
    private func waitUntil(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while !(await condition()), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await condition())
    }
    private func settled(_ store: DemoStore, _ id: UUID) async throws {
        try await waitUntil { store.analyses(for: id).first.map { !$0.state.isActive } == true }
    }

    @Test func enablingSimulatorDemoKeepsAnExistingPatientReference() throws {
        let store = DemoStore(start: .firstVisit)
        let patient = try store.addBaseline(recording: signal(), title: "Patient", source: "Test")
        try store.enableSimulatorDemo()
        try store.enableSimulatorDemo()
        #expect(store.activeBaselineID == patient)
        #expect(store.baselineVersions.count == 2)
        #expect(store.allowsSimulatorDemo)
        store.preferences.clinicLinked = true
        #expect(!store.allowsSimulatorDemo)
        #expect(throws: AnalysisWorkflowError.self) { try store.enableSimulatorDemo() }
    }

    @Test func demoReferenceAndOutcomePersistWithoutReplacingPatientBaseline() throws {
        let url = location()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
        let patientReference = try store.addBaseline(recording: signal(), title: "Patient reference", source: "Test")
        let demoID = try store.ensureDemoBaseline()
        #expect(try store.ensureDemoBaseline() == demoID)
        #expect(store.activeBaselineID == patientReference)
        let entry = RecordingEntry(date: .now, duration: 2, status: .notAnalyzed, heartRate: 0,
            reasons: [], notes: "", symptoms: [], device: .vest, origin: .simulated)
        store.save(entry, recording: signal(), demoBaselineID: demoID)
        #expect(store.hasDemoResult(for: entry))
        #expect(store.recordings.first?.status == .notAnalyzed)
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.hasDemoResult(for: entry))
        #expect(reopened.activeBaselineID == patientReference)
        #expect(reopened.baselineVersions.first { $0.id == demoID }?.origin == .simulated)
        var imported = entry
        imported.id = UUID()
        imported.origin = .imported
        store.save(imported, recording: signal(), demoBaselineID: demoID)
        #expect(!store.hasDemoResult(for: imported))
    }

    @Test func rawCaptureIsSavedBeforeAnalysisAndNoModelMeansNoConclusion() async throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let database = try ECGDatabase.onDisk(at: url)
        let store = DemoStore(start: .firstVisit, database: database)
        let raw = signal(), id = save(store, signal: signal())
        #expect(database.recording(for: id) != nil) // Synchronous durable capture, before the worker runs.
        try await settled(store, id)
        #expect(store.analyses(for: id).first?.state == .needsBaseline)
        #expect(store.recordings.first?.status == .notAnalyzed)
        try store.addBaseline(recording: raw, title: "Reference", source: "Test")
        try store.requestAnalysis(for: id)
        try await settled(store, id)
        #expect(store.analyses(for: id).first?.state == .modelUnavailable)
        #expect(store.analyses(for: id).count == 2)
        #expect(store.analyses(for: id).allSatisfy { $0.output == nil && $0.engineVersion == nil })
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.patientID == store.patientID)
        #expect(reopened.activeBaseline == store.activeBaseline)
        #expect(reopened.analyses(for: id) == store.analyses(for: id))
        #expect(reopened.recording(for: id) == store.recording(for: id))
    }

    @Test func versionsAreImmutableAndDeletingSourceKeepsReferenceCopy() async throws {
        let store = DemoStore(start: .firstVisit)
        let raw = signal(), id = save(store, signal: signal())
        try await settled(store, id)
        let first = try store.addBaseline(recording: raw, title: "First", source: "CSV")
        let selectedSignal = try #require(store.recording(for: id))
        let second = try store.addBaseline(recording: selectedSignal, title: "Second", source: "Saved ECG", sourceRecordingID: id)
        #expect(store.baselineVersions.map(\.version) == [1, 2])
        try store.selectBaseline(first)
        #expect(store.activeBaseline?.recording == raw)
        store.deleteRecording(id)
        #expect(store.baselineVersions.first(where: { $0.id == second })?.recording == selectedSignal)
        #expect(store.analysisAttempts.isEmpty)
        try store.selectBaseline(nil)
        #expect(store.activeBaseline == nil && store.baselineVersions.count == 2)
    }

    @Test func reprocessingPinsBaselineAndVersionAndDoesNotOverwriteSignalOrLegacyOutcome() async throws {
        let store = DemoStore(start: .firstVisit), engine = ControlledAnalysisEngine(waits: true)
        let first = try store.addBaseline(recording: signal(), title: "First", source: "Test")
        let raw = signal(), id = save(store, signal: signal(), clinicalStatus: .unsure)
        let before = store.recording(for: id)
        store.analysisEngine = engine
        let attemptID = try store.requestAnalysis(for: id)
        #expect(try store.requestAnalysis(for: id) == attemptID)
        try await waitUntil { await engine.inputs.count == 1 }
        try store.addBaseline(recording: raw, title: "New reference", source: "Test")
        await engine.finish()
        try await settled(store, id)
        let attempt = try #require(store.analyses(for: id).first)
        #expect(attempt.state == .completed && attempt.baselineID == first && attempt.baselineVersion == 1)
        #expect(attempt.engineVersion == engine.version)
        #expect(store.recording(for: id) == before)
        #expect(store.recordings.first?.status == .unsure)
        #expect(store.recordings.first?.notes == "Keep notes")
        #expect(store.recordings.first?.symptoms == [.racingHeart])
        #expect(await engine.inputs.first?.patientID == store.patientID)
        store.analysisEngine = nil
        try store.requestAnalysis(for: id)
        try await settled(store, id)
        #expect(store.analyses(for: id).first?.baselineVersion == 2)
        #expect(store.analyses(for: id).last == attempt)
    }

    @Test func engineFailureIsRetryableAndNeverBecomesAClinicalState() async throws {
        let store = DemoStore(start: .firstVisit)
        try store.addBaseline(recording: signal(), title: "Reference", source: "Test")
        store.analysisEngine = ControlledAnalysisEngine(fails: true)
        let raw = signal(), id = save(store, signal: signal())
        try await settled(store, id)
        #expect(store.analyses(for: id).first?.failureCode == "engineFailure")
        #expect(store.recordings.first?.status == .notAnalyzed)
        store.analysisEngine = ControlledAnalysisEngine()
        try store.requestAnalysis(for: id)
        try await settled(store, id)
        #expect(store.analyses(for: id).map(\.state) == [.completed, .failed])
        #expect(store.recording(for: id)?.channels == raw.channels)
    }

    @Test(arguments: ["cancel", "delete", "reset"])
    func lateEngineCompletionCannotResurrectDeletedOrCancelledData(action: String) async throws {
        let store = DemoStore(start: .firstVisit), engine = ControlledAnalysisEngine(waits: true)
        try store.addBaseline(recording: signal(), title: "Reference", source: "Test")
        store.analysisEngine = engine
        let patient = store.patientID, id = save(store, signal: signal())
        try await waitUntil { await engine.inputs.count == 1 }
        switch action {
        case "cancel": store.cancelAnalysis(for: id)
        case "delete": store.deleteRecording(id)
        default: store.reset(to: .firstVisit)
        }
        await engine.finish()
        try await Task.sleep(for: .milliseconds(100))
        if action == "cancel" {
            #expect(store.analyses(for: id).first?.state == .cancelled)
            #expect(store.recording(for: id) != nil)
        } else {
            #expect(store.analysisAttempts.isEmpty && store.recordings.isEmpty)
            #expect(store.recording(for: id) == nil)
        }
        if action == "reset" { #expect(store.patientID != patient && store.baselineVersions.isEmpty) }
    }

    @Test func restartMarksRunningAttemptInterruptedAndRetryAppendsAnotherAttempt() async throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let database = try ECGDatabase.onDisk(at: url)
        let store = DemoStore(start: .firstVisit, database: database)
        let id = save(store, signal: signal(), clinicalStatus: .noChange)
        let unfinished = ECGAnalysisAttempt(patientID: store.patientID, recordingID: id, signalID: store.recording(for: id)?.id,
            requestedAt: .now, baselineID: nil, baselineVersion: nil, engineVersion: nil, state: .running)
        try database.saveAnalysis(unfinished)
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.analyses(for: id).first?.state == .interrupted)
        #expect(reopened.recordings.first?.status == .noChange)
        try reopened.requestAnalysis(for: id)
        try await settled(reopened, id)
        #expect(reopened.analyses(for: id).map(\.state) == [.needsBaseline, .interrupted])
    }

    @Test func missingOrCorruptSignalsFailWithoutInventingResults() async throws {
        let store = DemoStore(start: .firstVisit)
        let absent = save(store, signal: nil)
        try await settled(store, absent)
        #expect(store.analyses(for: absent).first?.failureCode == "missingSignal")
        var corrupt = signal(); corrupt.channels[0].waveform.samples[0] = .nan
        #expect(throws: (any Error).self) { try store.addBaseline(recording: corrupt, title: "Bad", source: "Test") }
        let id = save(store, signal: corrupt)
        try await settled(store, id)
        #expect(store.analyses(for: id).first?.failureCode == "invalidSignal")
        #expect(store.recordings.allSatisfy { $0.status == .notAnalyzed })
    }

    @Test func batchRequestsAreIdempotentWhileQueuedAndKeepEveryPreviousAttempt() async throws {
        let store = DemoStore(start: .firstVisit)
        let ids = (0..<3).map { _ in save(store, signal: signal()) }
        try store.requestAnalysisForAllRecordings()
        #expect(store.analysisAttempts.count == 3)
        for id in ids { try await settled(store, id) }
        try store.addBaseline(recording: signal(), title: "Reference", source: "Test")
        try store.requestAnalysisForAllRecordings()
        for id in ids { try await settled(store, id) }
        #expect(store.analysisAttempts.count == 6)
        #expect(ids.allSatisfy { store.analyses(for: $0).first?.state == .modelUnavailable })
    }

    @Test func exportIncludesBaselineVersionsAndAttemptsAndDeleteAllRemovesThem() async throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
        try store.addBaseline(recording: signal(), title: "Reference", source: "Test")
        let id = save(store, signal: signal())
        try await settled(store, id)
        let archiveURL = try await store.exportArchive()
        defer { try? FileManager.default.removeItem(at: archiveURL.deletingLastPathComponent()) }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(LocalArchive.self, from: Data(contentsOf: archiveURL))
        #expect(archive.formatVersion == 2 && archive.baselines?.count == 1 && archive.analyses?.count == 1)
        #expect(archive.baselines?.first?.recording.channels == store.activeBaseline?.recording.channels)
        let oldPatient = store.patientID
        store.deleteAllLocalData()
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.patientID != oldPatient)
        #expect(reopened.baselineVersions.isEmpty && reopened.analysisAttempts.isEmpty && reopened.activeBaseline == nil)
    }

    @Test func blockedStorageCannotLaunchAnAnalysis() async throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        _ = try ECGDatabase.onDisk(at: url)
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV4.self), migrationPlan: ECGMigrationPlan.self,
                                          configurations: ModelConfiguration(url: url, allowsSave: false, cloudKitDatabase: .none))
        let store = DemoStore(start: .firstVisit, database: ECGDatabase(container: container))
        let engine = ControlledAnalysisEngine(); store.analysisEngine = engine
        let id = save(store, signal: signal())
        #expect(throws: (any Error).self) { try store.requestAnalysis(for: id) }
        #expect(store.analysisAttempts.isEmpty)
        #expect(await engine.inputs.isEmpty)
    }

    @Test func migrationFromV3AdoptsExistingReferenceExactlyOnce() throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let raw = signal(), id = UUID()
        do {
            let container = try ModelContainer(for: Schema(versionedSchema: SchemaV3.self), configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
            container.mainContext.insert(SchemaV3.CarePlanRecord(childName: "Existing child", childBirthDate: .now, conditionRaw: "other", careTeamName: "Clinic", careTeamPhone: "123", lastVisit: .now, nextVisit: .now, reminderTimes: [], baselineRecordedAt: raw.startDate, baselineHeartRate: 90, baselineSource: "Previous reference", baselineDeviceRaw: "vest", baselineSignal: try ECGSignalCoder.encode(raw), hasCompletedSetup: true, preferredDeviceRaw: "vest", completedRecordings: [:], snoozedUntil: nil, failedPINAttempts: 0, pinLockedUntil: nil))
            container.mainContext.insert(SchemaV3.RecordingRecord(id: id, date: .now, duration: raw.duration, statusRaw: "noChange", heartRate: 90, reasons: [], notes: "Old notes", symptomsRaw: [], deviceRaw: "vest", analyzerVersion: "old", contextRaw: "scheduled", diaryEntryID: nil, signal: try ECGSignalCoder.encode(raw)))
            try container.mainContext.save()
        }
        let store = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(store.storageProblem == nil && store.baselineVersions.count == 1)
        #expect(store.activeBaseline?.recording == raw && store.recording(for: id) == raw)
        #expect(store.recordings.first?.status == .noChange && store.recordings.first?.notes == "Old notes")
        #expect(store.recordings.first?.patientID == store.patientID)
        try store.selectBaseline(nil)
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.patientID == store.patientID && reopened.baselineVersions.count == 1)
        #expect(reopened.activeBaseline == nil && reopened.analysisAttempts.isEmpty)
    }
}
