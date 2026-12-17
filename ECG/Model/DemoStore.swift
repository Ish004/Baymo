import Foundation
import Observation
import os
import SwiftData

/// The app's state. The child, baseline, history and settings are kept in the database, the doctor PIN in the Keychain.
@Observable
@MainActor
final class DemoStore {
    enum StartPoint {
        /// An empty phone at the first clinic visit.
        case firstVisit
        /// Set-up done, with the demo child Ish and a few past recordings.
        case demo
    }

    enum PINCheck: Equatable {
        case correct
        case wrong(attemptsLeft: Int)
        case locked(until: Date)
    }

    /// Why recordings may not be kept. Home and the first set-up screen show a banner while one is set.
    enum StorageProblem: Equatable {
        /// The saved data couldn't be opened or read. This session runs in memory and the app keeps trying to open it.
        case couldNotOpen
        /// A change couldn't be written. It stays in memory for this session.
        case couldNotSave
    }

    /// Off for demos: every launch starts at the demo with Ish, in memory, and nothing is kept between launches, so the
    /// same flow can be walked again after a relaunch. The data saved on the phone is left as it was, for when this is on.
    nonisolated static let keepsDataBetweenLaunches = true
    static let maxPINAttempts = 5
    static let pinLockDuration: TimeInterval = 60
    /// The first recordings with each device show the full step-by-step guide.
    static let guidedRecordings = 3

    /// Transient completion screen after a successful explicit reset.
    var showsDataDeleted = false
    /// Kept only until the deletion receipt is dismissed; never written back to storage.
    var deletedChildName = ""
    #if DEBUG
    var designAuditDate: Date?
    #endif

    func homeDisplayDate(_ date: Date) -> Date {
        #if DEBUG
        if isUITesting, let designAuditDate { return designAuditDate }
        #endif
        return date
    }

    var child = DemoData.child { didSet { persistPlan() } }
    var preferences = AppPreferences() {
        didSet {
            persistPlan()
            if !isApplying, (oldValue.remindersEnabled != preferences.remindersEnabled || oldValue.journalReminderMinutes != preferences.journalReminderMinutes || oldValue.journalRemindersEnabled != preferences.journalRemindersEnabled) { rescheduleReminders() }
            if oldValue.vestDebugEnabled != preferences.vestDebugEnabled {
                bluetoothVest.recordsVestDebug = preferences.vestDebugEnabled == true
                if preferences.vestDebugEnabled != true { bluetoothVest.clearVestDebug() }
            }
        }
    }
    private(set) var patientID = UUID()
    private(set) var baselineVersions: [PatientBaselineVersion] = []
    private(set) var activeBaselineID: UUID?
    private(set) var analysisAttempts: [ECGAnalysisAttempt] = []
    @ObservationIgnored var analysisEngine: (any SavedECGAnalyzing)?
    @ObservationIgnored private var analysisTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var analysisEpoch = UUID()
    var baseline = DemoData.baseline { didSet { persistPlan() } }
    /// Every version of the doctor's recording plan. Change it with `adoptPlan(_:)`, so past days keep their version.
    var plans = PlanHistory([DemoData.plan]) { didSet { persistPlan() } }
    /// The start of the day of the last clinic visit.
    var lastVisit = DemoData.lastVisit { didSet { persistPlan() } }
    var nextVisit = DemoData.plan.until { didSet { persistPlan() } }
    /// The parent's reminder times, hour and minute only: one per check while the plan is at rest. Not versioned.
    var reminderTimes = DemoData.reminderTimes {
        didSet {
            persistPlan()
            if !isApplying { rescheduleReminders() }
        }
    }
    private(set) var recordings: [RecordingEntry] = []
    /// The signs the parent noted, newest first by when they started.
    private(set) var diary: [DiaryEntry] = []
    var hasCompletedSetup = false {
        didSet {
            persistPlan()
            if !isApplying, hasCompletedSetup { rescheduleReminders() }
        }
    }
    var snoozedUntil: Date? { didSet { persistPlan() } }
    /// Kept in the Keychain, never in the database.
    var doctorPIN = DemoData.doctorPIN {
        didSet {
            guard !isApplying else { return }
            pinStore.writePIN(doctorPIN)
        }
    }
    var failedPINAttempts = 0 { didSet { persistPlan() } }
    var pinLockedUntil: Date? { didSet { persistPlan() } }
    let externalVest = ExternalVestSource()
    let bluetoothVest = BluetoothVestSource()
    var preferredDevice = RecordingDevice.vest { didSet { persistPlan() } }
    /// The devices the parent can choose between. Apple Watch is hidden unless a flag turns it on.
    var offeredDevices = RecordingDevice.offered(appleWatch: RecordingDevice.appleWatchEnabled)
    /// The saved preference when it is offered, otherwise the vest.
    var chosenDevice: RecordingDevice {
        offeredDevices.contains(preferredDevice) ? preferredDevice : .vest
    }
    var completedRecordings: [RecordingDevice: Int] = [:] { didSet { persistPlan() } }
    /// Set when the parent taps "Start now" on a reminder.
    var pendingRecordingStart = false
    var pendingJournalStart = false
    /// Set while recordings may not be kept.
    private(set) var storageProblem: StorageProblem?

    // Facilitator settings
    var scenario: DemoScenario = .normal
    var looseElectrode: Electrode = .la
    var recordingLength: RecordingLength = .fifteenSeconds
    /// Where each device's recordings come from.
    var sourceModes: [RecordingDevice: SourceMode] = Dictionary(
        uniqueKeysWithValues: RecordingDevice.allCases.map { ($0, SourceMode.platformDefault(for: $0)) }
    )
    /// Files picked in the facilitator panel, per device.
    var loadedFiles: [RecordingDevice: LoadedRecording] = [:]
    var forceDue = false
    /// Whether "Draft — not approved by RSAB" badges show. Off by default.
    var showDraftBadges = false
    /// The microphone on "What's happening?" skips listening and hears `DiaryParsers.sampleVoiceNote`.
    var usesSampleVoiceNote = false
    var isUITesting = false
    /// Destructive demo controls are available only in an explicitly isolated demo session.
    var allowsDemoControls = false
    /// Set by `makeForLaunch` for a real launch only. Hosted unit tests and UI tests never schedule notifications.
    @ObservationIgnored private var schedulesReminders = false
    @ObservationIgnored private var reminderSchedulingTask: Task<Void, Never>?
    /// Set by `-pickSample <name>`: a bundled sample that stands in for the Files picker in UI tests.
    var sampleToPick: SampleRecording?

    /// Turns checked recordings into results. The ML model will take its place.
    @ObservationIgnored var analyzer: any RecordingAnalyzer = CaptureOnlyAnalyzer()
    @ObservationIgnored private let healthKitSource = HealthKitECGSource()
    /// Where changes are written. An in-memory database while the saved data can't be opened.
    @ObservationIgnored private var database: ECGDatabase
    @ObservationIgnored private var pinStore: any PINStore
    /// The way back to the saved data while this session runs in memory; nil once it is open.
    @ObservationIgnored private var unopenedStorage: UnopenedStorage?
    /// True while a load, a reset or a grouped change is applied, so the plan is saved once at the end.
    @ObservationIgnored private var isApplying = false
    @ObservationIgnored private var signalCache: [RecordingEntry.ID: ECGRecording] = [:]

    private struct UnopenedStorage {
        let openDatabase: @MainActor () throws -> ECGDatabase
        let pinStore: any PINStore
    }

    private enum StorageError: Error {
        case protectedDataUnavailable
    }

    private static let logger = Logger(subsystem: "com.danilmasnaviev.ECG", category: "DemoStore")

    /// `start: nil` opens what was saved, or the first visit when nothing was.
    /// When the saved data can't be read, the store runs in memory, leaves `database` untouched and reports `.couldNotOpen`.
    convenience init(
        start: StartPoint? = .demo,
        database: ECGDatabase? = nil,
        pinStore: any PINStore = InMemoryPINStore()
    ) {
        let database = database ?? .inMemory()
        self.init(start: start, opening: { database }, pinStore: pinStore, canOpen: true)
    }

    private init(
        start: StartPoint?,
        opening openDatabase: @escaping @MainActor () throws -> ECGDatabase,
        pinStore: any PINStore,
        canOpen: Bool
    ) {
        var opened: ECGDatabase?
        var failure: (any Error)?
        if canOpen {
            do { opened = try openDatabase() } catch { failure = error }
        } else {
            failure = StorageError.protectedDataUnavailable
        }
        self.database = opened ?? .inMemory()
        self.pinStore = pinStore
        if let opened {
            if let start {
                reset(to: start)
                return
            }
            do {
                try open(opened, pinStore: pinStore)
                return
            } catch {
                failure = error
            }
        }
        runInMemory(start: start, failure: failure, retrying: UnopenedStorage(openDatabase: openDatabase, pinStore: pinStore))
    }

    /// Unit tests hosted in the app and UI tests (`-uiTesting`) run in memory and never touch the saved data or the Keychain.
    /// So does every launch while `keepsData` is off, starting at the demo. Otherwise the saved data is opened; when it
    /// can't be, for example before the phone's first unlock, the store runs in memory until `retryOpeningStorage()` gets through.
    static func makeForLaunch(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        keepsData: Bool = keepsDataBetweenLaunches,
        isProtectedDataAvailable: Bool = true,
        pinStore: any PINStore = KeychainPINStore(),
        openDatabase: @escaping @MainActor () throws -> ECGDatabase = { try .onDisk() }
    ) -> DemoStore {
        let start: StartPoint? = arguments.contains("-skipSetup") ? .demo : nil
        let isHostedTest = ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"]
            .contains { environment[$0] != nil }
        let store: DemoStore
        if arguments.contains("-uiTesting"), arguments.contains("-persistentUITesting") {
            let url = URL.applicationSupportDirectory.appending(path: "ECG-UITests.store")
            store = DemoStore(start: arguments.contains("-resetTestData") ? .firstVisit : nil,
                              opening: { try .onDisk(at: url) }, pinStore: InMemoryPINStore(), canOpen: true)
        } else if arguments.contains("-uiTesting") || isHostedTest || arguments.contains("-skipSetup") {
            store = DemoStore(start: start ?? .firstVisit)
        } else if !keepsData {
            store = DemoStore(start: .demo)
        } else {
            store = DemoStore(start: start, opening: openDatabase, pinStore: pinStore, canOpen: isProtectedDataAvailable)
        }
        store.offeredDevices = RecordingDevice.offered(
            appleWatch: RecordingDevice.appleWatchEnabled || arguments.contains("-appleWatch"))
        store.isUITesting = arguments.contains("-uiTesting")
        #if DEBUG
        if store.isUITesting && arguments.contains("-testExternalFlow") {
            store.hasCompletedSetup = true
            store.child.name = "Ish"
            store.preferences.testRecordingSeconds = 30
        }
        store.usesTestVestFixture = store.isUITesting && arguments.contains("-testSimulatedVest")
        store.usesRealTimeTestRecording = (store.usesTestVestFixture && arguments.contains("-testRealTime")) || (store.isUITesting && arguments.contains("-testExternalFlow"))
        if store.usesTestVestFixture, let index = arguments.firstIndex(of: "-testDemoResult"), arguments.indices.contains(index + 1) {
            store.preferences.demoResult = DemoResultChoice(rawValue: arguments[index + 1])
        }
        if store.isUITesting, let index = arguments.firstIndex(of: "-testBluetoothState"), arguments.indices.contains(index + 1) {
            store.preferences.onboardingPage = "vest"
            store.bluetoothVest.showUITestState(arguments[index + 1])
        }
        #endif
        store.allowsDemoControls = arguments.contains("-skipSetup") && !arguments.contains("-persistentUITesting")
        store.schedulesReminders = !store.isUITesting && !isHostedTest && !store.allowsDemoControls
        store.forceDue = arguments.contains("-forceDue")
        #if DEBUG
        if store.isUITesting && arguments.contains("-sampleClinicLinked") {
            store.preferences.clinicLinked = true
        }
        if store.isUITesting, let index = arguments.firstIndex(of: "-auditOnboarding"), arguments.indices.contains(index + 1) {
            store.hasCompletedSetup = false
            store.preferences.onboardingPage = arguments[index + 1]
        }
        if store.isUITesting && arguments.contains("-auditOnceDaily") {
            var plan = store.plan
            plan.perDay = 1
            store.adoptPlan(plan)
        }
        if store.isUITesting, let index = arguments.firstIndex(of: "-auditHome"), arguments.indices.contains(index + 1) {
            let state = arguments[index + 1]
            let day = Calendar.current.startOfDay(for: .now)
            store.designAuditDate = day.addingTimeInterval(state == "evening" ? 21 * 3600 : 14 * 3600)
            var history = DemoData.history().filter { $0.entry.date < day }
            if state != "first" && state != "evening", var sample = history.first(where: { $0.entry.status == .noChange }) {
                sample.entry.id = UUID()
                sample.entry.date = day.addingTimeInterval(8 * 3600)
                sample.recording?.startDate = sample.entry.date
                history.insert(sample, at: 0)
                if state == "done" {
                    sample.entry.id = UUID()
                    sample.entry.date = day.addingTimeInterval(12 * 3600)
                    sample.recording?.startDate = sample.entry.date
                    history.insert(sample, at: 0)
                }
            }
            store.replaceHistory(history)
            store.preferences.dismissedFollowUpRecordingID = store.homeFollowUp(at: store.designAuditDate!)?.id
        }
        if store.isUITesting && arguments.contains("-sampleActivityTemplate") {
            store.hasCompletedSetup = true
            store.child.name = "Rakha"
            let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date.now.addingTimeInterval(-3600))!
            store.preferences.activityTemplates = [ActivityTemplate(title: "Drawing", startsAt: yesterday, repetition: .init(frequency: .daily))]
        }
        #endif
        store.usesSampleVoiceNote = store.isUITesting && arguments.contains("-sampleJournalVoice")
        if arguments.contains("-simulatedWatch") {
            store.sourceModes[.appleWatch] = .simulated
        }
        if let index = arguments.firstIndex(of: "-scenario"),
           arguments.indices.contains(index + 1),
           let scenario = DemoScenario(rawValue: arguments[index + 1]) {
            store.scenario = scenario
        }
        if let index = arguments.firstIndex(of: "-pickSample"),
           arguments.indices.contains(index + 1) {
            store.sampleToPick = SampleRecording(rawValue: arguments[index + 1])
        }
        // First minute only. The analyzer scores the first six 10-second windows and ignores the rest.
        if !store.isUITesting {
            store.analysisEngine = try? CoreMLSavedECGAnalyzer()
        }
        return store
    }

    /// Replaces everything saved with the chosen start point.
    func reset(to start: StartPoint) {
        stopAnalysisWorkers()
        baselineVersions = []; analysisAttempts = []
        isApplying = true
        let (plan, history) = Self.startingPoint(start)
        apply(plan)
        recordings = history.map { var entry = $0.entry; entry.patientID = patientID; return entry }
        diary = start == .demo ? DemoData.diary(history: history) : []
        signalCache = Dictionary(uniqueKeysWithValues: history.compactMap { item in
            item.recording.map { (item.entry.id, $0) }
        })
        doctorPIN = DemoData.doctorPIN
        pinStore.writePIN(nil)
        pendingRecordingStart = false
        pendingJournalStart = false
        scenario = .normal
        sourceModes = Dictionary(uniqueKeysWithValues: RecordingDevice.allCases.map { ($0, SourceMode.platformDefault(for: $0)) })
        loadedFiles = [:]
        looseElectrode = .la
        recordingLength = .fifteenSeconds
        forceDue = false
        isApplying = false
        write { try database.replaceAll(plan: currentPlan, history: recordings.map { ($0, recording(for: $0.id)) }, diary: diary, baselines: baselineVersions, analyses: analysisAttempts) }
        rescheduleReminders()
    }

    // MARK: - Saved data

    /// User-initiated deletion also clears app-owned export copies.
    func deleteAllLocalData() {
        externalVest.disconnect()
        bluetoothVest.disconnect()
        reset(to: .firstVisit)
        LocalArchive.removeTemporaryExports()
    }

    /// Opens the saved data when this session runs in memory because it couldn't be opened before.
    /// Called when protected data becomes available and when the app becomes active. Does nothing otherwise.
    func retryOpeningStorage() {
        guard let storage = unopenedStorage else { return }
        do {
            try open(try storage.openDatabase(), pinStore: storage.pinStore, keepingSession: true)
        } catch {
            Self.logger.error("The saved data still can't be opened: \(String(describing: error))")
        }
    }

    /// The container behind the current database, for background readers such as the export.
    var modelContainer: ModelContainer { database.container }

    func exportArchive() async throws -> URL {
        let archive = LocalArchive(formatVersion: 2, exportedAt: .now, profile: currentPlan,
                                   recordings: recordings.map { .init(entry: $0, signal: recording(for: $0.id)) }, diary: diary, baselines: baselineVersions, analyses: analysisAttempts)
        return try await Task.detached(priority: .userInitiated) { try archive.write() }.value
    }

    /// Retry the complete in-memory snapshot, including signals whose previous save failed.
    func retrySaving() {
        guard unopenedStorage == nil else { retryOpeningStorage(); return }
        do {
            try database.replaceAll(plan: currentPlan,
                                    history: recordings.map { (entry: $0, recording: recording(for: $0.id)) }, diary: diary, baselines: baselineVersions, analyses: analysisAttempts)
            storageProblem = nil
            for attempt in analysisAttempts where attempt.state.isActive && analysisTasks[attempt.id] == nil {
                transitionAnalysis(attempt.id, state: .interrupted, code: "saveRetried", detail: "Data is saved. Request analysis again to continue.")
            }
        } catch {
            storageProblem = .couldNotSave
        }
    }

    /// Reads the saved data from `database` and writes to it from now on. Throws, changing nothing, when it can't be read.
    /// `keepingSession`: when nothing is saved yet, this session's data is saved instead of starting at the first visit.
    private func open(_ database: ECGDatabase, pinStore: any PINStore, keepingSession: Bool = false) throws {
        let plan = try database.loadPlan()
        let entries = try database.loadEntries()
        let savedDiary = try database.loadDiary()
        let savedBaselines = try database.loadBaselines()
        let savedAnalyses = try database.loadAnalyses()
        if plan == nil && (!savedBaselines.isEmpty || !savedAnalyses.isEmpty) { throw CocoaError(.fileReadCorruptFile) }
        if let owner = plan?.patientID,
           savedBaselines.contains(where: { $0.patientID != owner }) || savedAnalyses.contains(where: { $0.patientID != owner })
            || entries.contains(where: { $0.patientID != nil && $0.patientID != owner }) {
            throw AnalysisWorkflowError.wrongPatient
        }
        let hasSavedData = !entries.isEmpty || !savedDiary.isEmpty
        let session = keepingSession && plan == nil && !hasSavedData
            ? recordings.map { (entry: $0, recording: recording(for: $0.id)) }
            : nil
        stopAnalysisWorkers()
        self.database = database
        self.pinStore = pinStore
        unopenedStorage = nil
        storageProblem = nil
        if let plan {
            isApplying = true
            apply(plan)
            baselineVersions = savedBaselines
            analysisAttempts = savedAnalyses
            recordings = entries
            diary = savedDiary
            signalCache = [:]
            doctorPIN = pinStore.readPIN() ?? DemoData.doctorPIN
            isApplying = false
        } else if hasSavedData {
            // The plan is missing but recordings or the diary were saved: keep them and set up again from the first visit.
            isApplying = true
            apply(Self.startingPoint(.firstVisit).plan)
            recordings = entries
            diary = savedDiary
            signalCache = [:]
            doctorPIN = pinStore.readPIN() ?? DemoData.doctorPIN
            isApplying = false
            write { try database.savePlan(currentPlan) }
        } else if let session {
            // Nothing was saved yet, so what was done while it couldn't be opened becomes the saved data.
            write { try database.replaceAll(plan: currentPlan, history: session, diary: diary, baselines: baselineVersions, analyses: analysisAttempts) }
            if doctorPIN == DemoData.doctorPIN, let savedPIN = pinStore.readPIN() {
                isApplying = true
                doctorPIN = savedPIN
                isApplying = false
            } else {
                pinStore.writePIN(doctorPIN)
            }
        } else {
            // Nothing saved yet. A PIN already in the Keychain survives, as it is not part of the saved data.
            let existingPIN = pinStore.readPIN()
            reset(to: .firstVisit)
            if let existingPIN { doctorPIN = existingPIN }
        }
        restoreAnalysisState()
    }

    /// Runs this session in memory, leaving the saved data untouched, until `retryOpeningStorage()` opens it.
    private func runInMemory(start: StartPoint?, failure: (any Error)?, retrying storage: UnopenedStorage) {
        Self.logger.error("The saved data can't be opened; running in memory: \(String(describing: failure))")
        let savedPIN = start == nil ? storage.pinStore.readPIN() : nil
        database = .inMemory()
        pinStore = InMemoryPINStore()
        unopenedStorage = storage
        storageProblem = .couldNotOpen
        reset(to: start ?? .firstVisit)
        if let savedPIN { doctorPIN = savedPIN }
    }

    private static func startingPoint(_ start: StartPoint) -> (plan: SavedPlan, history: [(entry: RecordingEntry, recording: ECGRecording?)]) {
        let history = start == .demo ? DemoData.history() : []
        let recordingPlan = start == .demo ? DemoData.plan : DemoData.firstVisitPlan
        var plan = SavedPlan(
            child: start == .demo ? DemoData.child : DemoData.blankChild,
            baseline: start == .demo ? DemoData.baseline : DemoData.placeholderBaseline,
            plans: PlanHistory([recordingPlan]),
            lastVisit: recordingPlan.effectiveFrom,
            nextVisit: recordingPlan.until,
            reminderTimes: start == .demo ? DemoData.reminderTimes : DemoData.firstVisitReminderTimes,
            hasCompletedSetup: start == .demo,
            preferredDevice: .vest,
            completedRecordings: start == .demo ? [.vest: history.filter { $0.entry.context == .scheduled }.count] : [:],
            snoozedUntil: nil,
            failedPINAttempts: 0,
            pinLockedUntil: nil
        )
        if start == .demo {
            plan.preferences.clinicConditionText = DemoData.conditionText
            plan.preferences.clinicDoctorName = DemoData.doctorName
        }
        return (plan, history)
    }

    private func apply(_ plan: SavedPlan) {
        patientID = plan.patientID ?? UUID()
        activeBaselineID = plan.activeBaselineID
        child = plan.child
        baseline = plan.baseline
        plans = plan.plans
        lastVisit = plan.lastVisit
        nextVisit = plan.nextVisit
        reminderTimes = plan.reminderTimes
        hasCompletedSetup = plan.hasCompletedSetup
        preferredDevice = plan.preferredDevice
        completedRecordings = plan.completedRecordings
        snoozedUntil = plan.snoozedUntil
        failedPINAttempts = plan.failedPINAttempts
        pinLockedUntil = plan.pinLockedUntil
        preferences = plan.preferences
    }

    private var currentPlan: SavedPlan {
        SavedPlan(
            child: child,
            baseline: baseline,
            plans: plans,
            lastVisit: lastVisit,
            nextVisit: nextVisit,
            reminderTimes: reminderTimes,
            hasCompletedSetup: hasCompletedSetup,
            preferredDevice: preferredDevice,
            completedRecordings: completedRecordings,
            snoozedUntil: snoozedUntil,
            failedPINAttempts: failedPINAttempts,
            pinLockedUntil: pinLockedUntil,
            preferences: preferences,
            patientID: patientID, activeBaselineID: activeBaselineID
        )
    }

    private func persistPlan() {
        guard !isApplying else { return }
        write { try database.savePlan(currentPlan) }
    }

    /// A failed save must not crash a recording session. The data stays in memory and the parent is told.
    private func write(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            Self.logger.error("Could not save: \(String(describing: error))")
            if storageProblem == nil { storageProblem = .couldNotSave }
        }
    }

    // MARK: - Recording

    var recordingSeconds: Int {
        if isUITesting && !usesRealTimeTestRecording { return 3 }
        if analyzer is CaptureOnlyAnalyzer { return preferences.testRecordingSeconds }
        return switch recordingLength {
        case .fifteenSeconds: 15
        case .oneMinute: 60
        case .prescribed: plan.durationMinutes * 60
        }
    }

    /// Delay between fake progress steps (vest check, pairing).
    var stepDelay: Duration { isUITesting ? .milliseconds(300) : .seconds(1) }

    /// How long to wait for a device to deliver a finished recording.
    var fetchTimeout: Duration { .seconds(90) }

    /// How long the live check waits for a device to report in.
    var liveCheckTimeout: Duration { isUITesting ? .seconds(5) : .seconds(20) }

    func capabilities(for device: RecordingDevice) -> SourceCapabilities {
        makeSource(for: device).capabilities
    }

    /// What the simulators read, at the moment they read it.
    var simulationSettings: SimulationSettings {
        SimulationSettings(
            scenario: scenario,
            resultScenario: preferences.demoResult?.signalScenario,
            looseElectrode: looseElectrode,
            restingHeartRate: Double(baseline.heartRate > 0 ? baseline.heartRate : DemoData.restingHeartRate),
            stepDelay: stepDelay
        )
    }

    /// In-process signals are test fixtures only; a saved demo preference never enables them.
    var usesTestVestFixture = false
    var usesRealTimeTestRecording = false

    func makeSource(for device: RecordingDevice) -> any ECGSource {
        // One-phone demo: the vest is simulated here, until RCBE delivers the real one.
        if device == .vest && usesOnPhoneVestDemo {
            let settings: () -> SimulationSettings = { [weak self] in self?.simulationSettings ?? SimulationSettings() }
            return SimulatedVestSource(settings: settings)
        }
        if device == .vest && !usesTestVestFixture {
            switch preferences.resolvedVestLink {
            case .wifi: return externalVest
            case .bluetooth: return bluetoothVest
            case .onPhone: return bluetoothVest
            }
        }
        let settings: () -> SimulationSettings = { [weak self] in self?.simulationSettings ?? SimulationSettings() }
        switch (device, sourceModes[device] ?? .simulated) {
        case (.appleWatch, .real):
            return healthKitSource
        case (.appleWatch, .simulated):
            return SimulatedWatchSource(settings: settings)
        case (.vest, .real), (.vest, .simulated):
            // No real vest adapter yet.
            return SimulatedVestSource(settings: settings)
        case (.otherDevice, .real), (.otherDevice, .simulated), (.otherDevice, .file):
            // Always a file the parent picks, whatever the facilitator panel says.
            return ChosenFileECGSource()
        case (.vest, .file), (.appleWatch, .file):
            return FileECGSource(device: device, file: loadedFiles[device])
        }
    }

    /// Plays a bundled sample as `device`'s recording.
    func useSample(_ sample: SampleRecording, for device: RecordingDevice) throws {
        loadedFiles[device] = try sample.load(as: device)
        sourceModes[device] = .file
    }

    /// Plays a CSV picked in the Files app as `device`'s recording.
    func useFile(at url: URL, for device: RecordingDevice) throws {
        loadedFiles[device] = try LoadedRecording.read(from: url, device: device)
        sourceModes[device] = .file
    }

    /// Home's Start skips Get ready when the chosen device runs the whole session on one screen (it reports its status
    /// and the app starts its recordings) and its guided recordings are done: the session's check replaces the checklist.
    var startsAtSession: Bool {
        let device = chosenDevice
        return RecordingFlow.step(after: .guide, capabilities: capabilities(for: device)) == .session && !needsGuide(for: device)
    }

    func needsGuide(for device: RecordingDevice) -> Bool {
        if analyzer is CaptureOnlyAnalyzer, device == .vest { return false }
        // The device is unknown, so there is nothing to guide.
        if device == .otherDevice { return false }
        return completedRecordings[device, default: 0] < Self.guidedRecordings
    }

    func save(_ entry: RecordingEntry, recording: ECGRecording?, demoBaselineID: UUID? = nil, demoComparison: ECGAnalysisOutput.Comparison = .noSignificantChange) {
        var entry = entry
        entry.patientID = patientID
        write { try database.insert(entry, recording: recording) }
        recordings.insert(entry, at: 0)
        if let diaryID = entry.diaryEntryID {
            updateDiaryEntry(diaryID) { $0.recordingID = entry.id }
        }
        if let recording { signalCache[entry.id] = recording }
        isApplying = true
        completedRecordings[entry.device, default: 0] += 1
        snoozedUntil = nil
        isApplying = false
        persistPlan()
        forceDue = false
        rescheduleReminders()
        if let demoBaselineID, entry.origin == .simulated, recording?.origin == .simulated,
           let reference = baselineVersions.first(where: { $0.id == demoBaselineID && $0.patientID == patientID && $0.origin == .simulated }),
           storageProblem == nil {
            let attempt = ECGAnalysisAttempt(patientID: patientID, recordingID: entry.id, signalID: recording?.id,
                requestedAt: .now, baselineID: reference.id, baselineVersion: reference.version,
                engineVersion: AnalysisEngineVersion(model: "demo-fixture/1", preprocessing: "generated-demo/1"),
                startedAt: .now, finishedAt: .now, state: .completed,
                detail: "Demo only: scripted outcome with a generated reference. No ML analysis or patient assessment.",
                output: ECGAnalysisOutput(comparison: demoComparison))
            analysisAttempts.insert(attempt, at: 0)
            write { try database.saveAnalysis(attempt) }
        } else if entry.status == .notAnalyzed, storageProblem == nil { _ = try? requestAnalysis(for: entry.id) }
    }

    /// Deletes a recording and its signal. A noted sign that pointed at it loses the link. Checks that counted it
    /// recompute, and today's reminders may reopen.
    func deleteRecording(_ id: RecordingEntry.ID) {
        cancelAnalysis(for: id)
        analysisAttempts.removeAll { $0.recordingID == id }
        write { try database.deleteRecording(id: id) }
        recordings.removeAll { $0.id == id }
        signalCache[id] = nil
        for entry in diary where entry.recordingID == id {
            updateDiaryEntry(entry.id) { $0.recordingID = nil }
        }
        rescheduleReminders()
    }

    func updateRecording(_ id: RecordingEntry.ID, _ change: (inout RecordingEntry) -> Void) {
        guard let index = recordings.firstIndex(where: { $0.id == id }) else { return }
        change(&recordings[index])
        let updated = recordings[index]
        write { try database.update(updated) }
    }

    /// Explicit Save from the shared symptom form. Editing a linked entry never creates a duplicate.
    @discardableResult
    func saveSymptoms(_ draft: NoteSignDraft, forRecording id: UUID, now: Date = .now) -> DiaryEntry? {
        guard draft.canSave, let index = recordings.firstIndex(where: { $0.id == id }) else { return nil }
        let previous = recordings[index].diaryEntryID.flatMap { linked in diary.first { $0.id == linked } }
        var entry = draft.entry(loggedAt: previous?.loggedAt ?? now)
        entry.id = previous?.id ?? entry.id
        entry.entryKind = .symptom
        entry.recordingID = id
        do {
            try database.saveSymptoms(entry, forRecording: id)
        } catch {
            Self.logger.error("Could not save symptoms: \(String(describing: error))")
            if storageProblem == nil { storageProblem = .couldNotSave }
            return nil
        }
        recordings[index].symptoms = entry.signs
        recordings[index].notes = entry.text
        recordings[index].diaryEntryID = entry.id
        diary.removeAll { $0.id == entry.id }
        diary.append(entry)
        diary.sort { $0.startedAt > $1.startedAt }
        return entry
    }

    /// Sets the signs of a recording, and of the diary entry it is linked to, so the two never differ.
    func setSigns(_ signs: Set<Symptom>, forRecording id: RecordingEntry.ID) {
        updateRecording(id) { $0.symptoms = signs }
        if let diaryID = recordings.first(where: { $0.id == id })?.diaryEntryID {
            updateDiaryEntry(diaryID) { $0.signs = signs }
        }
    }

    /// Sets the signs of a diary entry, and of the recording linked to it.
    func setSigns(_ signs: Set<Symptom>, forDiaryEntry id: DiaryEntry.ID) {
        updateDiaryEntry(id) { $0.signs = signs }
        if let recordingID = diary.first(where: { $0.id == id })?.recordingID {
            updateRecording(recordingID) { $0.symptoms = signs }
        }
    }

    /// The stored signal, read once per session.
    func recording(for id: RecordingEntry.ID) -> ECGRecording? {
        if let cached = signalCache[id] { return cached }
        guard let loaded = database.recording(for: id) else { return nil }
        signalCache[id] = loaded
        return loaded
    }

    /// Swaps the whole history, keeping the plan and the diary as they are. Diary entries lose links to recordings that are gone.
    func replaceHistory(_ history: [(entry: RecordingEntry, recording: ECGRecording?)]) {
        let kept = Set(history.map(\.entry.id))
        for entry in recordings where !kept.contains(entry.id) { cancelAnalysis(for: entry.id) }
        analysisAttempts.removeAll { !kept.contains($0.recordingID) }
        for index in diary.indices where diary[index].recordingID.map({ !kept.contains($0) }) ?? false {
            diary[index].recordingID = nil
        }
        write { try database.replaceAll(plan: currentPlan, history: history, diary: diary, baselines: baselineVersions, analyses: analysisAttempts) }
        recordings = history.map(\.entry)
        signalCache = Dictionary(uniqueKeysWithValues: history.compactMap { item in
            item.recording.map { (item.entry.id, $0) }
        })
    }

    // MARK: - Diary

    /// Saves a diary entry. A day's journal holds one of each activity: logging one again (from the list or
    /// by voice) updates the entry already there, keeping its id, rather than adding a second one.
    @discardableResult
    func addDiaryEntry(_ entry: DiaryEntry) -> DiaryEntry.ID {
        if entry.kind == .activity, let existing = sameDayActivity(entry.activityTitle, on: entry.startedAt) {
            updateDiaryEntry(existing.id) { saved in
                saved.startedAt = entry.startedAt
                saved.endedAt = entry.endedAt ?? saved.endedAt
                if !entry.text.isEmpty { saved.text = entry.text }
                saved.loggedAt = entry.loggedAt
            }
            return existing.id
        }
        write { try database.insertDiary(entry) }
        diary.append(entry)
        diary.sort { $0.startedAt > $1.startedAt }
        return entry.id
    }

    /// The activity with this name already in that day's journal, if there is one.
    func sameDayActivity(_ title: String, on day: Date) -> DiaryEntry? {
        diaryEntries(on: day).first {
            $0.kind == .activity && $0.activityTitle.localizedCaseInsensitiveCompare(title) == .orderedSame
        }
    }

    /// Changes a saved entry. Removing a sign removes its highlights.
    func updateDiaryEntry(_ id: DiaryEntry.ID, _ change: (inout DiaryEntry) -> Void) {
        guard let index = diary.firstIndex(where: { $0.id == id }) else { return }
        var entry = diary[index]
        change(&entry)
        entry.highlights.removeAll { !entry.signs.contains($0.sign) }
        diary[index] = entry
        diary.sort { $0.startedAt > $1.startedAt }
        write { try database.updateDiary(entry) }
    }

    /// Deletes an entry. A recording made during it stays, without the link.
    func deleteDiaryEntry(_ id: DiaryEntry.ID) {
        write { try database.deleteDiary(id: id) }
        diary.removeAll { $0.id == id }
        for index in recordings.indices where recordings[index].diaryEntryID == id {
            recordings[index].diaryEntryID = nil
        }
    }

    /// The entries whose sign started on `day`, oldest first.
    func diaryEntries(on day: Date) -> [DiaryEntry] {
        let calendar = Calendar.current
        return diary
            .filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// Scenarios play once, then the next attempt is normal again.
    func consumeScenario() {
        scenario = .normal
    }

    /// A file's attempt never shows a scenario, so it leaves one armed for the simulated vest.
    func consumeScenario(for capabilities: SourceCapabilities?) {
        guard !(capabilities?.choosesFile ?? false) else { return }
        consumeScenario()
    }

    // MARK: - Plan

    /// The version in force from today on, or the first-visit plan when none was saved.
    var plan: RecordingPlan {
        plans.current ?? RecordingPlan.defaultPlan(startingOn: lastVisit)
    }

    /// Starts `plan` today, replacing a version that already starts today, and makes its `until` the next visit.
    /// Earlier days keep the version they had. While the plan is at rest, the parent keeps one reminder per check.
    func adoptPlan(_ plan: RecordingPlan, at now: Date = .now) {
        var plan = plan
        plan.effectiveFrom = now
        if case .setTimes(let times) = plan.timing {
            plan.timing = .setTimes(ReminderDefaults.sorted(times))
        }
        isApplying = true
        plans.adopt(plan)
        nextVisit = plan.until
        if plan.timing == .atRest {
            reminderTimes = Self.reminderTimes(reminderTimes, count: plan.perDay)
        }
        isApplying = false
        persistPlan()
        rescheduleReminders()
    }

    /// Plans the dated reminders for the next 14 days from the plan, the parent's times and what is recorded.
    /// Before setup is complete, for example after a reset to the first visit, it removes them. Does nothing in tests.
    func rescheduleReminders(at now: Date = .now) {
        guard schedulesReminders else { return }
        let previous = reminderSchedulingTask
        previous?.cancel()
        let child = child
        let plan = plan
        guard hasCompletedSetup && preferences.remindersEnabled else {
            reminderSchedulingTask = Task {
                await previous?.value
                guard !Task.isCancelled else { return }
                ReminderScheduler.cancelAll()
            }
            return
        }
        let reminders = ReminderScheduler.plannedReminders(
            from: now, plans: plans, reminderTimes: reminderTimes, recordings: recordings
        )
        let journalMinutes = preferences.journalRemindersEnabled == false ? nil : preferences.journalReminderMinutes
        reminderSchedulingTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await ReminderScheduler.reschedule(child: child, plan: plan, reminders: reminders, journalMinutes: journalMinutes)
        }
    }

    /// Finishes first-visit setup: the visit and the plan's first version start today, whatever day setup began.
    func completeSetup(at now: Date = .now) {
        let plan = plan
        isApplying = true
        plans = PlanHistory([])
        isApplying = false
        startNewVisit(at: now)
        adoptPlan(plan, at: now)
        hasCompletedSetup = true
    }

    /// Replaces the profile, baseline, and schedule from a finished clinic link. Recordings and the diary stay.
    /// A different child id clears the send cursor so the next sync is a full history for that child.
    func applyClinicLink(_ payload: ClinicLinkPayload, at now: Date = .now) {
        let previousID = patientID
        isApplying = true
        patientID = payload.profile.id
        if previousID != payload.profile.id {
            preferences.clinicSendCursor = nil
            preferences.careDoctorName = nil
        }
        child.name = payload.profile.fullName
        child.birthDate = payload.profile.birthDate
        child.condition = HeartCondition.matching(payload.profile.conditionText)
        preferences.clinicSex = payload.profile.sex.rawValue
        preferences.clinicNickname = payload.profile.nickname
        preferences.clinicSetupNotes = payload.profile.setupNotes
        preferences.clinicConditionText = payload.profile.conditionText
        preferences.clinicRecordWhenSymptoms = payload.schedule.recordWhenSymptoms
        preferences.clinicLinked = true
        preferences.simulatorDemoEnabled = false
        preferences.onPhoneVestDemo = false
        preferences.clinicDoctorName = nil
        isApplying = false
        persistPlan()

        if let baseline = payload.baseline,
           let signal = baseline.recording.recording(recordedAt: baseline.recordedAt),
           (try? ECGSignalIntegrity.validate(signal)) != nil {
            _ = try? addBaseline(
                recording: signal,
                title: baseline.fileName.isEmpty ? "Clinic baseline" : baseline.fileName,
                source: "Clinic"
            )
            self.baseline = Baseline(
                recordedAt: baseline.recordedAt,
                heartRate: 0,
                source: "Clinic",
                device: .otherDevice,
                recording: signal
            )
        }

        var updated = plan
        updated.days = ClinicScheduleMap.days(payload.schedule)
        updated.perDay = 1
        updated.durationMinutes = ClinicScheduleMap.duration(payload.schedule.durationMinutes)
        updated.timing = .setTimes([ClinicScheduleMap.reminder(payload.schedule, on: now)])
        updated.position = plan.position
        updated.until = nextVisit
        adoptPlan(updated, at: now)
    }

    /// Drops the clinic link only. The name, recordings, diary, and send cursor stay.
    func unlinkClinic() {
        preferences.clinicLinked = false
    }

    /// Clears the send cursor only. The next sync sends the whole history. Recordings stay.
    func clearClinicSendCursor() {
        preferences.clinicSendCursor = nil
    }

    func clinicSyncPayload(at now: Date = .now) -> ClinicSyncPayload {
        var signals: [RecordingEntry.ID: ECGRecording] = [:]
        for entry in recordings {
            if let signal = recording(for: entry.id) {
                signals[entry.id] = signal
            }
        }
        return ClinicSyncBuild.payload(
            childID: patientID,
            newerThan: preferences.clinicSendCursor,
            recordings: recordings,
            signals: signals,
            missedSlots: missedSlotTimes(through: now),
            diary: diary
        )
    }

    func advanceClinicCursor(payload: ClinicSyncPayload, completedAt: Date) {
        let dates = payload.recordings.map(\.startDate) + payload.diary.map(\.startedAt)
        preferences.clinicSendCursor = ClinicSyncClock.advanced(
            existing: preferences.clinicSendCursor,
            itemDates: dates,
            completedAt: completedAt
        )
    }

    private func missedSlotTimes(through now: Date) -> [Date] {
        let calendar = Calendar.current
        guard let first = plans.versions.map(\.effectiveFrom).min() else { return [] }
        var day = calendar.startOfDay(for: first)
        let end = calendar.startOfDay(for: now)
        var slots: [Date] = []
        while day <= end {
            for check in planDay(day, now: now).checks {
                if case .missed = check.state {
                    slots.append(check.time)
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return slots
    }

    /// A clinic visit today. The plan stays as it is until the doctor changes it.
    func startNewVisit(at now: Date = .now) {
        lastVisit = Calendar.current.startOfDay(for: now)
        rescheduleReminders(at: now)
    }

    /// `times` with exactly `count` entries, in time order: the first ones kept, then 07:00, 16:00 and 19:00 for the
    /// places that are missing.
    private static func reminderTimes(_ times: [Date], count: Int) -> [Date] {
        let count = max(count, 0)
        let kept = Array(ReminderDefaults.sorted(times).prefix(count))
        let defaults = ReminderDefaults.times(count: 3)
        let padded = kept + defaults.dropFirst(min(kept.count, defaults.count)).prefix(count - kept.count)
        return ReminderDefaults.sorted(padded)
    }

    /// The day as the plan version in force on it judges it, as things stand at `now`.
    func planDay(_ day: Date, now: Date = .now) -> PlanDay {
        PlanChecks.day(day, plans: plans, reminderTimes: reminderTimes, recordings: recordings, now: now)
    }

    /// The 7-day block holding `day`, on a number-of-times-a-week version.
    func block(containing day: Date, now: Date = .now) -> PlanBlock? {
        PlanChecks.block(containing: day, plans: plans, recordings: recordings, now: now)
    }

    // MARK: - Schedule

    var isSnoozed: Bool {
        guard let snoozedUntil else { return false }
        return snoozedUntil > .now
    }

    /// Set times: due from 30 minutes before a time until an hour after, unless that check is done.
    /// At rest: due once the next check's reminder time has come, until the check is done or the day ends.
    func isRecordingDue(at now: Date = .now) -> Bool {
        if forceDue { return true }
        if let snoozedUntil {
            if now < snoozedUntil { return false }
            if now < snoozedUntil.addingTimeInterval(60 * 60) { return true }
        }
        if isAtRest(on: now) {
            return PlanChecks.isDue(at: now, plans: plans, reminderTimes: reminderTimes, recordings: recordings)
        }
        return todaySlots(at: now).contains { slot in
            if case .done = slot.state { return false }
            return (slot.time.addingTimeInterval(-30 * 60)...slot.time.addingTimeInterval(60 * 60)).contains(now)
        }
    }

    func snooze() {
        snoozedUntil = .now.addingTimeInterval(15 * 60)
        forceDue = false
    }

    /// What Home's next-check card says at `now`. Due and snoozed come first, then the plan decides.
    func nextCheck(at now: Date = .now) -> NextCheckStatus {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        // At rest, a reminder is only a nudge, not a time to record at: Home doesn't say "It's time to record".
        let atRest = plans.version(on: today).map { $0.timing == .atRest } ?? true
        if !atRest {
            if isRecordingDue(at: now) { return .due }
            if let snoozedUntil, snoozedUntil > now { return .snoozed(until: snoozedUntil) }
        }
        if let last = plans.current, calendar.startOfDay(for: last.until) < today { return .planEnded(last.until) }
        let next = PlanChecks.nextRecordingDay(after: today, plans: plans)
        guard let plan = plans.version(on: today), plan.expectsChecks(on: today) else { return .notRecordingDay(next: next) }
        if case .setTimes = plan.timing {
            guard let time = checkTime(at: now) else { return .notRecordingDay(next: next) }
            return .setTime(time, PartOfDay(hour: calendar.component(.hour, from: time)))
        }
        if let rule = plan.days.blockRule {
            guard let found = block(containing: today, now: now) else { return .notRecordingDay(next: next) }
            return .block(done: found.done, expected: found.expected, unit: rule.unit)
        }
        let open = planDay(today, now: now).checks.filter { !Self.isDone($0) }
        guard let first = open.first else { return .doneToday(next: next) }
        // The shown time stops at 23:59: that is the cap, not a reminder.
        let parts = calendar.dateComponents([.hour, .minute], from: first.time)
        let isCap = parts.hour == 23 && parts.minute == 59
        return .remainingToday(open.count, reminder: first.time > now && !isCap ? first.time : nil)
    }

    /// The check time Home's card is for. At rest: the next check still to do, today or on the next recording day.
    /// Set times: the open one a recording now would count toward, the closest one today while a check is due or
    /// snoozed, otherwise the next one.
    func checkTime(at now: Date = .now) -> Date? {
        if let open = openCheck(at: now) { return open.time }
        if isAtRest(on: now) { return nextOpenTime(after: now) }
        let isSnoozed = snoozedUntil.map { $0 > now } ?? false
        guard isRecordingDue(at: now) || isSnoozed else { return nextOpenTime(after: now) }
        let today = todaySlots(at: now).map(\.time)
        return today.min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
            ?? nextOpenTime(after: now)
    }

    /// Today's check that a recording made now counts toward. At rest: the first one still to do. Set times: not done yet, with its window open.
    /// Nil when a recording now would be an extra one.
    func openCheck(at now: Date = .now) -> DaySlot? {
        let slots = todaySlots(at: now)
        if isAtRest(on: now) {
            return slots.first { $0.state == .next }
        }
        return slots.first { slot in
            guard slot.state == .next || slot.state == .upcoming else { return false }
            return DaySlots.counts(now, toward: slot.time)
        }
    }

    /// Whether `entry` was recorded on top of the plan.
    func isExtra(_ entry: RecordingEntry) -> Bool {
        PlanChecks.isExtra(entry, plans: plans, reminderTimes: reminderTimes, recordings: recordings)
    }

    /// The next check still to do after `now`: later today, otherwise the first one on the next recording day.
    private func nextOpenTime(after now: Date) -> Date? {
        let laterToday = todaySlots(at: now).filter { !Self.isDone($0) && $0.time > now }.map(\.time).min()
        if let laterToday { return laterToday }
        guard let day = PlanChecks.nextRecordingDay(after: now, plans: plans) else { return nil }
        if let first = planDay(day, now: now).checks.filter({ !Self.isDone($0) }).map(\.time).min() { return first }
        // A number of times a week has no checks laid out ahead: its first reminder stands in.
        let calendar = Calendar.current
        return reminderTimes.first.flatMap { reminder in
            let parts = calendar.dateComponents([.hour, .minute], from: reminder)
            return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day)
        }
    }

    /// Whether the version in force on `day` lets the child record at rest, any time of day.
    private func isAtRest(on day: Date) -> Bool {
        plans.version(on: day)?.timing == .atRest
    }

    private static func isDone(_ slot: DaySlot) -> Bool {
        if case .done = slot.state { true } else { false }
    }

    /// Today's checks and what became of them, for Home's Today card.
    func todaySlots(at now: Date = .now) -> [DaySlot] {
        planDay(now, now: now).checks
    }

    /// History's week strip, Monday to Sunday, oldest week first: from the week the plan or the recordings started to
    /// this one. A day's `extras` are its extra recordings and its recordings during signs.
    func weeks(at now: Date = .now, including selectedDay: Date? = nil) -> [(start: Date, days: [DaySlots.Day])] {
        let calendar = Calendar.current
        let first = ([plans.versions.first?.effectiveFrom, selectedDay] + recordings.map(\.date) + diary.map(\.startedAt))
            .compactMap { $0 }.min() ?? now
        let last = max(now, selectedDay ?? now)
        return DaySlots.weekStarts(from: first, through: last).map { start in
            let days = (0..<7).compactMap { offset -> DaySlots.Day? in
                guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
                let planDay = planDay(day, now: now)
                return (day: day, slots: planDay.checks, extras: planDay.extras.sorted { $0.time < $1.time })
            }
            return (start: start, days: days)
        }
    }

    // MARK: - Doctor PIN

    /// Checks a PIN attempt. Too many wrong tries lock doctor access for a while.
    func verifyPIN(_ pin: String, at now: Date = .now) -> PINCheck {
        if let pinLockedUntil, now < pinLockedUntil {
            return .locked(until: pinLockedUntil)
        }
        if pin == doctorPIN {
            failedPINAttempts = 0
            pinLockedUntil = nil
            return .correct
        }
        failedPINAttempts += 1
        if failedPINAttempts >= Self.maxPINAttempts {
            failedPINAttempts = 0
            let until = now.addingTimeInterval(Self.pinLockDuration)
            pinLockedUntil = until
            return .locked(until: until)
        }
        return .wrong(attemptsLeft: Self.maxPINAttempts - failedPINAttempts)
    }
}

/// What Home's next-check card shows.
nonisolated enum NextCheckStatus: Equatable {
    case due
    case snoozed(until: Date)
    /// Set-times versions: today's card as it is now.
    case setTime(Date, PartOfDay)
    /// At rest, checks still open today. `reminder` is the next open check's time when it is still ahead today.
    case remainingToday(Int, reminder: Date?)
    case doneToday(next: Date?)
    case notRecordingDay(next: Date?)
    case block(done: Int, expected: Int, unit: PlanBlockUnit)
    case planEnded(Date)
}

// MARK: - Patient references and independent analysis lifecycle
extension DemoStore {
    var activeBaseline: PatientBaselineVersion? {
        baselineVersions.first { $0.id == activeBaselineID && $0.patientID == patientID }
    }

    func analyses(for recordingID: UUID) -> [ECGAnalysisAttempt] {
        analysisAttempts.filter { $0.recordingID == recordingID && $0.patientID == patientID }
            .sorted { $0.requestedAt > $1.requestedAt }
    }

    @discardableResult
    func addBaseline(recording: ECGRecording, title: String, source: String, sourceRecordingID: UUID? = nil, makeActive: Bool = true) throws -> UUID {
        guard storageProblem == nil else { throw AnalysisWorkflowError.storageUnavailable }
        try ECGSignalIntegrity.validate(recording)
        if let sourceRecordingID {
            guard let entry = recordings.first(where: { $0.id == sourceRecordingID }),
                  entry.patientID == nil || entry.patientID == patientID,
                  self.recording(for: sourceRecordingID) == recording else { throw AnalysisWorkflowError.wrongPatient }
        }
        let version = PatientBaselineVersion(id: UUID(), patientID: patientID,
            version: (baselineVersions.map(\.version).max() ?? 0) + 1, createdAt: .now,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Reference ECG" : title.trimmingCharacters(in: .whitespacesAndNewlines),
            sourceRecordingID: sourceRecordingID, sourceDescription: source, recording: recording)
        baselineVersions.append(version)
        if makeActive { activeBaselineID = version.id }
        write { try database.addBaseline(version, plan: currentPlan) }
        if storageProblem != nil { throw AnalysisWorkflowError.storageUnavailable }
        return version.id
    }

    func hasDemoResult(for entry: RecordingEntry) -> Bool {
        entry.origin == .simulated && analyses(for: entry.id).contains {
            $0.engineVersion?.model == "demo-fixture/1" && $0.state == .completed
        }
    }

    /// Explicit demo setup also supports older local profiles without resetting their history.
    func enableSimulatorDemo() throws {
        guard !preferences.isClinicLinked else { throw AnalysisWorkflowError.wrongPatient }
        let id = try ensureDemoBaseline()
        if activeBaselineID == nil { try selectBaseline(id) }
        preferences.simulatorDemoEnabled = true
    }

    var allowsSimulatorDemo: Bool {
        preferences.simulatorDemoEnabled == true && !preferences.isClinicLinked
    }

    /// Team testing tools appear in Profile only for test runs, developer launches, or when switched on in the facilitator panel.
    var showsTeamTools: Bool {
        isUITesting || allowsDemoControls || preferences.showsTeamTools == true
    }

    /// The one-phone demo is on, and a clinic link hasn't replaced it.
    var usesOnPhoneVestDemo: Bool {
        preferences.onPhoneVestDemo == true && !preferences.isClinicLinked
    }

    /// The reminder times the parent picks, one per check. A linked plan keeps the doctor's time as a set time;
    /// moving it keeps the schedule and only moves the reminder.
    var parentReminderTimes: [Date] {
        get {
            if case .setTimes(let times) = plan.timing { return times }
            return reminderTimes
        }
        set {
            let sorted = ReminderDefaults.sorted(newValue)
            if case .setTimes = plan.timing {
                var updated = plan
                updated.timing = .setTimes(sorted)
                adoptPlan(updated)
            } else {
                reminderTimes = sorted
            }
        }
    }

    /// The made-up demo child, shown the way a clinic link would show a real one.
    func applyDemoProfile() {
        child = DemoData.child
        preferences.clinicConditionText = DemoData.conditionText
        preferences.clinicDoctorName = DemoData.doctorName
    }

    /// A generated fixture for the on-phone demo. Never replaces the patient's active reference.
    func ensureDemoBaseline() throws -> UUID {
        if let existing = baselineVersions.first(where: {
            $0.patientID == patientID && $0.sourceDescription == "Built-in demo / 1" && $0.origin == .simulated
        }) { return existing.id }
        guard var signal = SimulatedVestSource.recording(for: .normal, looseElectrode: .ra,
                restingHeartRate: 80, endingAt: .now) else { throw AnalysisWorkflowError.invalidSignal }
        signal.origin = .simulated
        return try addBaseline(recording: signal, title: "Demo baseline", source: "Built-in demo / 1", makeActive: false)
    }

    func selectBaseline(_ id: UUID?) throws {
        guard storageProblem == nil else { throw AnalysisWorkflowError.storageUnavailable }
        if let id, !baselineVersions.contains(where: { $0.id == id && $0.patientID == patientID }) {
            throw AnalysisWorkflowError.baselineMissing
        }
        activeBaselineID = id
        persistPlan()
        if storageProblem != nil { throw AnalysisWorkflowError.storageUnavailable }
    }

    /// Never changes the original ECG or its legacy interpretation. Reprocessing appends a new attempt.
    @discardableResult
    func requestAnalysis(for recordingID: UUID) throws -> UUID {
        guard storageProblem == nil else { throw AnalysisWorkflowError.storageUnavailable }
        guard let entry = recordings.first(where: { $0.id == recordingID }) else { throw AnalysisWorkflowError.recordingMissing }
        guard entry.patientID == nil || entry.patientID == patientID else { throw AnalysisWorkflowError.wrongPatient }
        if let active = analyses(for: recordingID).first(where: { $0.state.isActive }) { return active.id }
        let signal = recording(for: recordingID)
        let reference = activeBaseline
        let engine = analysisEngine
        let attempt = ECGAnalysisAttempt(patientID: patientID, recordingID: recordingID, signalID: signal?.id,
            requestedAt: .now, baselineID: reference?.id, baselineVersion: reference?.version, engineVersion: engine?.version)
        analysisAttempts.insert(attempt, at: 0)
        write { try database.saveAnalysis(attempt) }
        guard storageProblem == nil else { throw AnalysisWorkflowError.storageUnavailable }
        let epoch = analysisEpoch
        analysisTasks[attempt.id] = Task { [weak self] in
            await self?.processAnalysis(attempt.id, signal: signal, reference: reference, engine: engine, epoch: epoch)
        }
        return attempt.id
    }

    func requestAnalysisForAllRecordings() throws {
        for entry in recordings { try requestAnalysis(for: entry.id) }
    }

    func cancelAnalysis(for recordingID: UUID) {
        for attempt in analyses(for: recordingID) where attempt.state.isActive {
            transitionAnalysis(attempt.id, state: .cancelled, detail: "The original ECG is still saved.")
            analysisTasks[attempt.id]?.cancel()
            analysisTasks[attempt.id] = nil
        }
    }

    private func processAnalysis(_ id: UUID, signal: ECGRecording?, reference: PatientBaselineVersion?,
                                 engine: (any SavedECGAnalyzing)?, epoch: UUID) async {
        defer { analysisTasks[id] = nil }
        guard canFinishAnalysis(id, epoch: epoch) else { return }
        transitionAnalysis(id, state: .running)
        guard storageProblem == nil else {
            transitionAnalysis(id, state: .failed, code: "storageUnavailable", detail: AnalysisWorkflowError.storageUnavailable.localizedDescription)
            return
        }
        guard let signal else {
            transitionAnalysis(id, state: .failed, code: "missingSignal", detail: AnalysisWorkflowError.recordingMissing.localizedDescription)
            return
        }
        do { try ECGSignalIntegrity.validate(signal) }
        catch {
            transitionAnalysis(id, state: .failed, code: "invalidSignal", detail: error.localizedDescription)
            return
        }
        guard let reference else {
            transitionAnalysis(id, state: .needsBaseline, detail: "Select a reference ECG in the patient's profile, then request analysis again.")
            return
        }
        do { try ECGSignalIntegrity.validate(reference.recording) }
        catch {
            transitionAnalysis(id, state: .failed, code: "invalidBaseline", detail: error.localizedDescription)
            return
        }
        guard let engine else {
            transitionAnalysis(id, state: .modelUnavailable, detail: "The recording and baseline are saved. ECG comparison will be available when a model is connected.")
            return
        }
        guard let attempt = analysisAttempts.first(where: { $0.id == id }), reference.patientID == patientID else { return }
        let input = ECGAnalysisInput(patientID: patientID, recordingID: attempt.recordingID, recording: signal, baseline: reference)
        do {
            let work = Task.detached(priority: .userInitiated) { try await engine.analyze(input) }
            let output = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            guard canFinishAnalysis(id, epoch: epoch) else { return }
            transitionAnalysis(id, state: .completed, output: output)
        } catch is CancellationError {
            guard canFinishAnalysis(id, epoch: epoch) else { return }
            transitionAnalysis(id, state: .interrupted, code: "cancelledExecution", detail: "Analysis stopped before completion. You can try again.")
        } catch {
            guard canFinishAnalysis(id, epoch: epoch) else { return }
            transitionAnalysis(id, state: .failed, code: "engineFailure", detail: "The analysis engine could not finish. The original ECG is saved; you can try again.")
        }
    }

    private func canFinishAnalysis(_ id: UUID, epoch: UUID) -> Bool {
        guard !Task.isCancelled, epoch == analysisEpoch,
              let attempt = analysisAttempts.first(where: { $0.id == id }), attempt.state.isActive,
              attempt.patientID == patientID else { return false }
        return recordings.contains { $0.id == attempt.recordingID }
    }

    private func transitionAnalysis(_ id: UUID, state: AnalysisState, code: String? = nil, detail: String? = nil,
                                    output: ECGAnalysisOutput? = nil) {
        guard let index = analysisAttempts.firstIndex(where: { $0.id == id }), analysisAttempts[index].state.isActive else { return }
        analysisAttempts[index].state = state
        analysisAttempts[index].failureCode = code
        analysisAttempts[index].detail = detail
        analysisAttempts[index].output = output
        if state == .running { analysisAttempts[index].startedAt = .now }
        if !state.isActive { analysisAttempts[index].finishedAt = .now }
        let saved = analysisAttempts[index]
        write { try database.saveAnalysis(saved) }
    }

    private func stopAnalysisWorkers() {
        analysisEpoch = UUID()
        for task in analysisTasks.values { task.cancel() }
        analysisTasks = [:]
    }

    /// Once-only adoption of old patient identity/reference. Interrupted work never becomes a medical result.
    private func restoreAnalysisState() {
        for index in recordings.indices where recordings[index].patientID == nil {
            recordings[index].patientID = patientID
            let entry = recordings[index]
            write { try database.update(entry) }
        }
        persistPlan()
        if baselineVersions.isEmpty, let signal = baseline.recording, (try? ECGSignalIntegrity.validate(signal)) != nil {
            _ = try? addBaseline(recording: signal, title: "Existing reference ECG", source: baseline.source)
        }
        for attempt in analysisAttempts where attempt.state.isActive {
            transitionAnalysis(attempt.id, state: .interrupted, code: "appRestarted", detail: "The app closed before analysis finished. The ECG is saved; request analysis again.")
        }
    }
}
