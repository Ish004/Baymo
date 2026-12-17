# Saved Data, Reminder Fix, CSV Export and Dataset Runs — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The app keeps its data across relaunches in SwiftData, opens the recording flow when a reminder is tapped, lets the doctor export recordings as CSV, and can run a folder of real ECGs (ZZU pECG) through the signal check and the rules.

**Architecture:**
- SwiftData sits under `DemoStore` as a repository (`ECGDatabase`). Screens keep using `DemoStore`'s value types; `DemoStore` writes each change through and reads everything back at launch.
- Signals are stored compactly in external storage and loaded on demand.
- The CSV writer is a pure type next to the existing parser.
- Dataset runs are a Python converter plus an env-gated Swift test.

**Tech Stack:** Swift 5 mode, SwiftUI, SwiftData, Security (Keychain), UserNotifications, Swift Testing, XCUITest, Python 3 with `wfdb`.

**Spec:** `docs/superpowers/specs/2026-10-21-persistence-export-datasets-design.md`

## Global Constraints

- **Toolchain:** Xcode 27.1, iOS 27, `SWIFT_VERSION = 5.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, approachable concurrency on.
  - Pure types are `nonisolated`.
  - `ECGDatabase` and `DemoStore` are main-actor and use `ModelContainer.mainContext`.
- **Dependencies:** no third-party Swift dependencies. The Python `wfdb` package lives only in a virtual environment at `~/Datasets/ZZU-pECG/.venv`.
- **Project file:** don't edit `project.pbxproj`. New files in `ECG/`, `ECGTests/`, `ECGUITests/` are picked up automatically.
- **Commits:** author danilmvv (the repo config is already set); no `Co-Authored-By` or other trailers.
- **Data rules:**
  - No ZZU data, converted CSV or results file enters git.
  - Everything dataset-related lives under `~/Datasets/ZZU-pECG/`.
- **Tests and storage:** unit tests and UI tests never touch the on-disk store or the real Keychain item.
  - `DemoStore()` and `-uiTesting` are in memory.
  - Tests that need disk use a fresh temporary folder.
  - Keychain tests use a unique service name and delete it afterwards.
- **UI:** parents never see waveforms, reasons or exports; export is in doctor mode only. Existing accessibility identifiers stay unchanged.
- **Running tests:**
  ```bash
  SIM=61136236-B8AE-4F1D-A23B-26CFF94A05B8
  xcrun simctl bootstatus $SIM -b > /dev/null
  xcodebuild test -project ECG.xcodeproj -scheme ECG -destination "platform=iOS Simulator,id=$SIM" \
    -derivedDataPath build/DerivedData -parallel-testing-enabled NO \
    -only-testing:ECGTests/<Suite> 2>&1 | grep -E "error:|passed|failed|TEST (SUCCEEDED|FAILED)" | tail -40
  ```
  - Use `-only-testing:ECGTests` for all unit tests and `-only-testing:ECGUITests` for UI tests (14 today, about 5 minutes).
  - Only one of *our* xcodebuild runs at a time. Two long-running `AgentDeviceRunnerUITests` xcodebuild processes belong to something else: leave them alone.
  - If a run hangs at "Waiting for simulator":
    1. kill only your own xcodebuild;
    2. `xcrun simctl shutdown $SIM`;
    3. wait until it shows `Shutdown`;
    4. boot it with `bootstatus -b`.

## Review Focus

1. **The app is killed right after a recording is saved:** the recording is still there on the next launch, because every write saves the context at once. Covered in Task 2: `aWriteIsOnDiskWithoutAnotherSave`.
2. **The saved store can't be opened (corrupt, or an incompatible schema):** the app starts in memory instead of crashing at launch. Covered in Task 2 (`aCorruptStoreFailsToOpen`) and Task 3 (`launchFallsBackToMemoryWhenTheStoreCannotOpen`).
3. **A parent's note with commas, quotes or a line break:** it stays one cell in `recordings.csv`. Covered in Task 5: `notesAreQuotedAsOneCell`.
4. **A recording whose leads differ in length:** the export writes the common length without crashing. Covered in Task 5: `unevenLeadsExportTheCommonLength`.
5. **The doctor changes the PIN and the app is relaunched:** the new PIN still works, and a reset brings back 1234. Covered in Task 3: `doctorPINLivesInThePINStore`.

---

### Task 1: Compact signal encoding and stored status values

**Files:**
- Modify: `ECG/Model/Models.swift`
  - `Waveform`: custom `Codable`.
  - `RecordingStatus`: becomes `String`-backed.
- Create: `ECG/Persistence/ECGSignalCoder.swift`
- Test: `ECGTests/SignalCoderTests.swift`

**Interfaces:**
- **Produces:**
  - `Waveform` encodes `samples` as `Data` (raw Float32, little-endian) under the key `samples`, and `sampleRate` as `Double`.
  - `RecordingStatus: String` with cases `noChange`, `abnormal`, `unsure`.
  - `nonisolated enum ECGSignalCoder { static func encode(_ recording: ECGRecording) throws -> Data; static func decode(_ data: Data) throws -> ECGRecording }`, a binary property list.

- [ ] **Step 1: Write the failing tests** in `ECGTests/SignalCoderTests.swift`:
  - `waveformStoresSamplesAsRawFloat32`:
    1. JSON-encode `Waveform(samples: [1.5, -2.25], sampleRate: 500)`.
    2. Decode it as `[String: Any]` with `JSONSerialization`; the `samples` value is a base64 string whose decoded `Data` has `count == 8`.
    3. Decoding back gives an equal `Waveform`.
  - `fiveMinutesRoundTripExactlyAndCompactly`: `let r = syntheticVest(seconds: 300)`; `let data = try ECGSignalCoder.encode(r)`; `#expect(try ECGSignalCoder.decode(data) == r)`; `#expect(data.count < 1_900_000)`.
  - `statusesHaveStableRawValues`: `RecordingStatus.noChange.rawValue == "noChange"`, `RecordingStatus(rawValue: "unsure") == .unsure`, `RecordingStatus(rawValue: "abnormal") == .abnormal`.
- [ ] **Step 2: Run them to verify they fail.** Run `-only-testing:ECGTests/SignalCoderTests`. Expected: build error (`ECGSignalCoder` missing) or failures.
- [ ] **Step 3: Implement.**
  - Write `Waveform`'s custom `init(from:)` / `encode(to:)` with `withUnsafeBytes` and copy-out, assuming little-endian.
  - `ECGSignalCoder` uses `PropertyListEncoder` with `outputFormat = .binary`.
  - Add the `String` raw type to `RecordingStatus`.
- [ ] **Step 4: Run the tests.** Run `-only-testing:ECGTests/SignalCoderTests`, then `-only-testing:ECGTests/ECGRecordingTests` (its JSON round trip must still pass). Expected: pass.
- [ ] **Step 5: Commit.** `git commit -m "Encode signals compactly and give statuses stable raw values"`

---

### Task 2: SwiftData schema, database and PIN store

**Files:**
- Create: `ECG/Persistence/Schema.swift`, `ECG/Persistence/ECGDatabase.swift`, `ECG/Persistence/PINStore.swift`
- Test: `ECGTests/ECGDatabaseTests.swift`

**Interfaces:**
- **Consumes:** `ECGSignalCoder` (Task 1); `ChildProfile`, `Baseline`, `RecordingEntry`, `RecordingDevice`, `Symptom`, `HeartCondition`, `RecordingPosition` (Models.swift).
- **Produces:**
  - `enum SchemaV1: VersionedSchema` (version 1.0.0) with nested `@Model final class CarePlanRecord` and `@Model final class RecordingRecord`, plus `enum ECGMigrationPlan: SchemaMigrationPlan` (schemas `[SchemaV1.self]`, no stages).
  - **`CarePlanRecord` stored properties (scalars, no JSON blobs):**
    - child: `childName`, `childBirthDate`, `conditionRaw`, `careTeamName`, `careTeamPhone`, `recordingTimes: [Date]`, `durationMinutes`, `positionRaw`;
    - baseline: `baselineRecordedAt`, `baselineHeartRate`, `baselineSource`, `baselineDeviceRaw`, `@Attribute(.externalStorage) baselineSignal: Data?`;
    - settings: `hasCompletedSetup`, `preferredDeviceRaw`, `completedRecordings: [String: Int]`, `snoozedUntil: Date?`, `failedPINAttempts`, `pinLockedUntil: Date?`.
  - **`RecordingRecord` stored properties:** `@Attribute(.unique) id: UUID`, `date`, `duration`, `statusRaw`, `heartRate`, `reasons: [String]`, `notes`, `symptomsRaw: [String]`, `deviceRaw`, `analyzerVersion: String?`, `@Attribute(.externalStorage) signal: Data?`.
  - `struct SavedPlan { var child: ChildProfile; var baseline: Baseline; var hasCompletedSetup: Bool; var preferredDevice: RecordingDevice; var completedRecordings: [RecordingDevice: Int]; var snoozedUntil: Date?; var failedPINAttempts: Int; var pinLockedUntil: Date? }`
  - **`@MainActor final class ECGDatabase`:**
    - `static func inMemory() -> ECGDatabase`
    - `static func onDisk(at url: URL = ECGDatabase.defaultURL) throws -> ECGDatabase`. `defaultURL` = Application Support/`ECG.store`; creates the folder.
    - `func loadPlan() -> SavedPlan?`
    - `func savePlan(_ plan: SavedPlan) throws`
    - `func loadEntries() -> [RecordingEntry]`: newest first, no signals.
    - `func insert(_ entry: RecordingEntry, recording: ECGRecording?) throws`
    - `func update(_ entry: RecordingEntry) throws`: metadata only; keeps the signal.
    - `func recording(for id: UUID) -> ECGRecording?`
    - `func replaceAll(plan: SavedPlan, history: [(entry: RecordingEntry, recording: ECGRecording?)]) throws`
    - Every write ends with `try context.save()`.
  - **PIN store:**
    - `protocol PINStore: AnyObject { func readPIN() -> String?; func writePIN(_ pin: String?) }`
    - `final class KeychainPINStore: PINStore { init(service: String = "com.danilmasnaviev.ECG.doctorPIN") }`: generic password, account `doctor`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`; `nil` deletes the item.
    - `final class InMemoryPINStore: PINStore`
  - **Model change needed here:** in `RecordingEntry`, `let id = UUID()` becomes `var id = UUID()` so loaded entries keep their id. (Task 3 removes `recording`; leave it for now, and leave it out of the database.)

- [ ] **Step 1: Write the failing tests** in `ECGTests/ECGDatabaseTests.swift` (`@MainActor`). Each test uses a fresh temporary store URL and removes it at the end.
  - `aPlanSurvivesReopening`:
    1. Save a plan: child name `"Ish"`; recording times 08:00 and 18:00 today; `durationMinutes = 5`; `position = .sitting`; baseline with `recording: syntheticVest(heartRate: 104)` and `heartRate = 104`; `completedRecordings = [.vest: 2]`; `snoozedUntil` set; `failedPINAttempts = 3`.
    2. Open a second `ECGDatabase` on the same URL.
    3. Expect: `child.name == "Ish"`; `child.recordingTimes.map(\.time)` equal; `.sitting`; `baseline.recording == syntheticVest(heartRate: 104)`; `completedRecordings[.vest] == 2`; `failedPINAttempts == 3`.
  - `entriesSurviveReopeningNewestFirst`:
    1. Insert two entries (yesterday, today), each with a recording.
    2. `update` today's notes to `"slept badly"` and symptoms to `[.breathing, .tiresQuickly]`.
    3. Reopen. Expect: `loadEntries()` gives `[today, yesterday]` by id; notes and symptoms survive; `recording(for: today.id)` equals the inserted recording; `status`, `analyzerVersion` and `device` survive.
  - `aWriteIsOnDiskWithoutAnotherSave` (Review Focus 1): insert one entry, then immediately open a second `ECGDatabase` on the URL (no other call). The entry is there.
  - `replaceAllRemovesOldEntries`: insert 2; `replaceAll(plan:history:)` with 3 new; reopen → exactly the 3 new ids.
  - `aCorruptStoreFailsToOpen` (Review Focus 2): write `Data("not a store".utf8)` to the URL; `#expect(throws: (any Error).self) { try ECGDatabase.onDisk(at: url) }`.
  - `inMemoryDatabasesAreSeparate`: insert into one `inMemory()`; a second `inMemory()` has no entries.
  - `keychainPINRoundTrips`:
    1. `KeychainPINStore(service: "ECGTests.\(UUID())")`.
    2. `writePIN("2468")`; a new instance with the same service reads `"2468"`.
    3. `writePIN(nil)` → `readPIN() == nil`.
- [ ] **Step 2: Run them to verify they fail.** Run `-only-testing:ECGTests/ECGDatabaseTests`. Expected: build error.
- [ ] **Step 3: Implement** the schema, `ECGDatabase` (mapping between records and `SavedPlan` / `RecordingEntry`) and the PIN stores.
  - If SwiftData refuses `[String: Int]` or `[Date]` attributes on this SDK, store `completedRecordings` as two `Int`s (`completedVest`, `completedWatch`) and the recording times as `Data` of `[Double]` (time intervals). Note it in the report.
- [ ] **Step 4: Run the tests.** Run `-only-testing:ECGTests/ECGDatabaseTests`, then `-only-testing:ECGTests`. Expected: all pass.
- [ ] **Step 5: Commit.** `git commit -m "Add the SwiftData schema, database and Keychain PIN store"`

---

### Task 3: `DemoStore` keeps its data in the database

**Files:**
- Modify: `ECG/Model/DemoStore.swift`, `ECG/Model/Models.swift`, `ECG/Model/DemoData.swift`, `ECG/Features/Recording/RecordingFlow.swift`, `ECG/Features/Doctor/DoctorHistoryView.swift`
  - `Models.swift`: `RecordingEntry` loses `recording`; `PendingResult.entry` changes accordingly.
  - `DemoData.swift`: `history()` returns pairs.
  - `RecordingFlow.swift`: `finish` saves the signal.
  - `DoctorHistoryView.swift`: loads the signal through the store.
- Modify tests that set `store.recordings` directly or read `entry.recording`:
  - `ECGTests/ECGTests.swift`: `RecordingDueTests`, `GuideCounterTests`.
  - `ECGTests/RecordingFlowTests.swift`: `DemoDataTests`.
- Test: `ECGTests/StorePersistenceTests.swift`

**Interfaces:**
- **Consumes:** `ECGDatabase`, `SavedPlan`, `PINStore`, `KeychainPINStore`, `InMemoryPINStore` (Task 2).
- **Produces:**
  - `DemoStore.init(start: StartPoint? = .demo, database: ECGDatabase = .inMemory(), pinStore: any PINStore = InMemoryPINStore())`:
    - when `start` is nil, load the saved plan and entries;
    - when nothing is saved, start at `.firstVisit` and save it.
  - `static func makeForLaunch(arguments: [String] = ProcessInfo.processInfo.arguments, openDatabase: () throws -> ECGDatabase = { try .onDisk() }) -> DemoStore`:
    - `-uiTesting` → in memory with `InMemoryPINStore`, and `openDatabase` is never called;
    - otherwise `openDatabase()` with `KeychainPINStore()`; if it throws, fall back to in memory and set `isUsingTemporaryStorage = true`;
    - `-skipSetup` → `start: .demo`, otherwise `nil`;
    - the other launch arguments behave as today.
  - `private(set) var recordings: [RecordingEntry]`
  - `func save(_ entry: RecordingEntry, recording: ECGRecording?)`
  - `func updateRecording(_ id: RecordingEntry.ID, _ change: (inout RecordingEntry) -> Void)`: same signature; writes through.
  - `func recording(for id: RecordingEntry.ID) -> ECGRecording?`: cached per session.
  - `func replaceHistory(_ history: [(entry: RecordingEntry, recording: ECGRecording?)])`
  - `var doctorPIN: String`: read from and written to `pinStore`; defaults to `DemoData.doctorPIN` when none is stored. `reset(to:)` writes `nil`.
  - `private(set) var isUsingTemporaryStorage = false`
  - **Write-through:** `child`, `baseline`, `hasCompletedSetup`, `snoozedUntil`, `failedPINAttempts`, `pinLockedUntil`, `preferredDevice` and `completedRecordings` save the plan whenever they change. Don't save while a load or reset is being applied.
  - **Not stored:** the facilitator settings and `pendingRecordingStart`.
  - `reset(to:)` replaces the saved data in one call to `database.replaceAll(plan:history:)`, so the facilitator's "Start from the first clinic visit", "Skip to Home with the demo child" and "Reset demo data" overwrite what was saved.
  - `RecordingEntry` without `recording`. `PendingResult.entry(date:notes:symptoms:)` is unchanged, and `RecordingFlow.finish` calls `store.save(entry, recording: result.recording)`.
  - `DemoData.history() -> [(entry: RecordingEntry, recording: ECGRecording?)]`
  - `DoctorRecordingDetailView` reads `store.recording(for: entry.id)` for the device model, the device reading and the waveform.

- [ ] **Step 1: Write the failing tests** in `ECGTests/StorePersistenceTests.swift` (`@MainActor`, temporary URLs):
  - `aRecordingSurvivesRelaunch`:
    1. `store1 = DemoStore(start: .firstVisit, database: .onDisk(at: url))`.
    2. `store1.child.name = "Ish"`.
    3. `store1.save(entry, recording: syntheticVest())`.
    4. `store1.updateRecording(entry.id) { $0.notes = "slept badly" }`.
    5. `store2 = DemoStore(start: nil, database: .onDisk(at: url))`.
    6. Expect: `child.name == "Ish"`; `recordings.map(\.id) == [entry.id]`; `notes == "slept badly"`; `recording(for: entry.id) == syntheticVest()`; `completedRecordings[.vest] == 1`.
  - `noSavedDataStartsAtTheFirstVisit`: `start: nil` on an empty URL → `!hasCompletedSetup`, `child.name.isEmpty`, `recordings.isEmpty`.
  - `resetReplacesSavedData`: `store1` on the URL with one saved entry; `store1.reset(to: .demo)`. A new store with `start: nil` has 3 recordings, `child.name == "Rakha Hidayat"`, and `recording(for:)` non-nil for each.
  - `doctorPINLivesInThePINStore` (Review Focus 5):
    1. Shared `InMemoryPINStore`; `store.doctorPIN = "2468"` → `pinStore.readPIN() == "2468"`.
    2. A new store with the same `pinStore` has `doctorPIN == "2468"` and `verifyPIN("2468") == .correct`.
    3. `reset(to: .demo)` → `doctorPIN == "1234"`.
  - `launchFallsBackToMemoryWhenTheStoreCannotOpen` (Review Focus 2): `makeForLaunch(arguments: [], openDatabase: { throw CocoaError(.fileReadCorruptFile) })` → `isUsingTemporaryStorage`, `!hasCompletedSetup`.
  - `uiTestingNeverOpensTheDisk`: `makeForLaunch(arguments: ["-uiTesting", "-skipSetup"], openDatabase: { Issue.record("disk opened"); throw CocoaError(.fileNoSuchFile) })` → `hasCompletedSetup`, and no issue is recorded.
- [ ] **Step 2: Run them to verify they fail.** Run `-only-testing:ECGTests/StorePersistenceTests`. Expected: build error.
- [ ] **Step 3: Implement**, and update the callers and the existing tests to the new interfaces.
  - `RecordingDueTests`: replace `store.recordings = …` with `store.replaceHistory(…)`.
  - `DemoDataTests`: check `history.allSatisfy { $0.recording != nil }` on the pairs.
- [ ] **Step 4: Run the unit tests and then the UI tests.** Run `-only-testing:ECGTests`, then `-only-testing:ECGUITests`. Expected: everything passes, 14 UI tests.
- [ ] **Step 5: Commit.** `git commit -m "Keep the child, baseline, history and settings in SwiftData"`

---

### Task 4: Tapping a reminder opens the recording flow

**Root cause** (crash report `~/Library/Logs/DiagnosticReports/ECG-2026-10-16-101620.ips`): SIGABRT from `NSAssertionHandler` in `-[UIApplication _performBlockAfterCATransactionCommitSynchronizes:]`, on thread `com.apple.root.user-initiated-qos.cooperative`, called from `@objc closure #1 in AppDelegate.userNotificationCenter(_:didReceive:)`. The `nonisolated … async` delegate method makes the system's completion handler run on a background thread, and UIKit asserts the main thread.

**Files:**
- Modify: `ECG/App/AppDelegate.swift`
- Modify: `ECG/Model/DemoStore.swift` (launch argument)
- Test: `ECGUITests/ECGUITests.swift` (new test)

**Interfaces:**
- **Produces:** launch argument `-reminderIn <seconds>`. Once the app is running, it asks for notification permission and calls `ReminderScheduler.scheduleTest(after:child:)`. It is handled in `AppDelegate` after launch, so permission isn't requested from `makeForLaunch`.

- [ ] **Step 1: Write the failing UI test** `testTappingAReminderOpensTheRecording`:
  1. Launch with `-uiTesting -skipSetup -reminderIn 3`.
  2. If the notification permission alert appears on SpringBoard (`XCUIApplication(bundleIdentifier: "com.apple.springboard")`), tap "Allow".
  3. Wait up to 20 s for the banner, a SpringBoard element whose label contains the child's first name or the reminder title, and tap it.
  4. Expect `app.buttons["flow.continue"].waitForExistence(timeout: 10)`, with the app still running (`app.state == .runningForeground`).
- [ ] **Step 2: Run it to verify it fails.** Run `-only-testing:ECGUITests/ECGUITests/testTappingAReminderOpensTheRecording`. Expected: the app crashes on the tap, so the test fails.
- [ ] **Step 3: Fix.** The delegate methods must call their completion on the main thread. Implement the completion-handler variants, hop to the main actor, then call `handleReminder(action:)` followed by `completionHandler()` (for `willPresent`, `completionHandler([.banner, .list, .sound])`), or make the methods main-actor isolated. Either is fine if the regression test passes. The existing `ReminderActionTests` must keep passing.
- [ ] **Step 4: Run the tests.** Run the new UI test, then `-only-testing:ECGTests/ReminderActionTests`. Expected: pass.
- [ ] **Step 5: Commit.** `git commit -m "Call the reminder delegate's completion on the main thread so tapping a reminder no longer crashes"`

---

### Task 5: CSV export for the doctor

**Files:**
- Create: `ECG/Signal/ECGCSVWriter.swift` (pure), `ECG/Features/Doctor/RecordingExporter.swift` (main-actor, files and zip)
- Modify: `ECG/Features/Doctor/DoctorHistoryView.swift` (export one), `ECG/Features/Doctor/DoctorAccessView.swift` (export all)
- Test: `ECGTests/ECGCSVWriterTests.swift`

**Interfaces:**
- **Consumes:** `DemoStore.recordings`, `DemoStore.recording(for:)` (Task 3); `ECGCSVParser` (existing).
- **Produces:**
  - **`nonisolated enum ECGCSVWriter`:**
    - `static func csv(for recording: ECGRecording, entry: RecordingEntry?) -> String`. Comment lines in this order:
      - `# sampleRate=<Int or decimal>`
      - `# units=mV`
      - `# device=<deviceModel ?? device.title>`
      - `# start=<ISO 8601 UTC, e.g. 2026-10-21T08:03:00Z>`
      - then, when `entry` is given: `# status=<rawValue>`, `# heartRate=<Int>`, `# analyzer=<version>` (only if present), `# signs=<Symptom raw values in Symptom.allCases order joined by ;>` (only if any)

      Then the header row of stored leads' raw values, then rows of `%.4f` values joined by `,`. The row count is the shortest lead.
    - `static func fileName(for entry: RecordingEntry) -> String` → `yyyy-MM-dd_HHmm_<first 6 lowercase hex of id>.csv`, in UTC.
    - `static func index(_ rows: [(entry: RecordingEntry, file: String, deviceModel: String?)]) -> String`
      - Header exactly: `file,start,device,device_model,duration_s,status,heart_rate,analyzer,signs,note`.
      - Fields containing a comma, a quote or a line break are wrapped in double quotes, with quotes doubled.
      - `duration_s` is an integer number of seconds.
  - **`@MainActor enum RecordingExporter`:**
    - `static func exportOne(_ entry: RecordingEntry, store: DemoStore) throws -> URL`: a temporary file.
    - `static func writeFolder(store: DemoStore, to folder: URL) throws -> [URL]`: `recordings.csv`, plus one CSV per recording that has a signal.
    - `static func exportAll(store: DemoStore) throws -> URL`: a zip of that folder, made with `NSFileCoordinator` `.forUploading`.
  - **UI:**
    - The doctor's recording screen has an Export share item (`doctor.exportRecording`) when the recording has a signal.
    - The doctor screen has "Export all recordings" (`doctor.exportAll`) that prepares the zip and shares it.
    - Both use the system share sheet.

- [ ] **Step 1: Write the failing tests** in `ECGTests/ECGCSVWriterTests.swift`:
  - `anExportReadsBackAsTheSameRecording`:
    1. `syntheticVest(seconds: 30)` and an entry (status `.unsure`, heart rate 122, symptoms `[.tiresQuickly, .breathing]`, analyzer `"Prototype rules 0.2"`) → csv.
    2. `ECGCSVParser.parse(csv, name: "x.csv", device: .vest)`.
    3. Expect: `storedLeads == [.i, .ii, .v1]`; `sampleRate == 500`; every sample within `0.00005` of the original; `deviceModel == "Test vest"`.
  - `commentLinesCarryTheOutcome`: the csv contains the lines `# status=unsure`, `# heartRate=122`, `# analyzer=Prototype rules 0.2`, `# signs=breathing;tiresQuickly`, and a `# start=` line matching `^# start=\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$`.
  - `unevenLeadsExportTheCommonLength` (Review Focus 4): leads I with 1,000 samples and V1 with 600 → 600 data rows.
  - `notesAreQuotedAsOneCell` (Review Focus 3):
    - the note `He said "ouch", then slept` appears as `"He said ""ouch"", then slept"`;
    - a note with `\n` is quoted;
    - the first line equals the header string above.
  - `fileNamesAreSortableAndUnique`: an entry dated `2026-10-21 08:03 UTC` → name matches `^2026-10-21_0803_[0-9a-f]{6}\.csv$`.
  - `exportAllWritesTheIndexAndOneFilePerRecording` (`@MainActor`): `DemoStore()` (demo, 3 recordings with signals) → `writeFolder` returns 4 URLs including `recordings.csv`, and the index has 4 lines; `exportAll` returns an existing non-empty `.zip`.
- [ ] **Step 2: Run them to verify they fail.** Run `-only-testing:ECGTests/ECGCSVWriterTests`. Expected: build error.
- [ ] **Step 3: Implement the writer, the exporter and the two doctor UI entry points.**
- [ ] **Step 4: Run the tests.** Run `-only-testing:ECGTests/ECGCSVWriterTests`, then `-only-testing:ECGTests`, then `-only-testing:ECGUITests`. Expected: pass.
- [ ] **Step 5: Commit.** `git commit -m "Let the doctor export recordings as CSV"`

---

### Task 6: Dataset tooling

**Files:**
- Create: `scripts/wfdb_to_csv.py`, `ECGTests/DatasetRun.swift` (test-target helpers), `ECGTests/DatasetRunTests.swift`

**Interfaces:**
- **Produces:**
  - **`scripts/wfdb_to_csv.py --records <dir> --out <dir> [--attributes <AttributesDictionary.csv>] [--leads I,II,V1] [--icd-prefix Q2]... [--no-cardio] [--limit N] [--seed 1]`:**
    - finds `*.hea` recursively and reads each record with `wfdb.rdrecord` (`p_signal` in mV, `fs`, `sig_name`, lead names matched case-insensitively);
    - writes our CSV with `# sampleRate=`, `# units=mV`, `# device=ZZU pECG <record>`, `# patient=`, `# ageDays=`, `# sex=` and `# icd10=<codes joined by ;>` (from the attributes file when given);
    - writes values to 4 decimals and skips records with NaN in a chosen lead, reporting them;
    - **selection:** `--icd-prefix` keeps patients having any matching code and includes all of their records; `--no-cardio` keeps records with none of the codes listed in `DiseaseCode.csv` (a sibling of the attributes file); `--limit` caps the records, and the random sample uses `--seed`.
    - It prints counts.
  - **`DatasetRun` (test target):**
    - `static func comments(in text: String) -> [String: String]`
    - `static func baselinePairs(_ files: [(file: String, patient: String?)]) -> [(baseline: String, later: String)]`: first by file name within a patient.
    - `static func run(folder: URL) throws -> (rows: [String], summary: String)`: writes `dataset-results.csv` with columns `file,patient,icd10,passed,failed_step,best_lead,heart_rate,beats,baseline_file,status_vs_baseline`.
  - **`DatasetRunTests`:** a suite enabled only when `ProcessInfo.processInfo.environment["DATASET_CSV_DIR"]` is set (pass `TEST_RUNNER_DATASET_CSV_DIR`). It runs `DatasetRun.run` on that folder and prints the summary:
    - total, passed %, failures by step;
    - median heart rate for the CHD group (any `Q2` code) and the others;
    - status counts for later records against their baseline.
  - The helper tests always run.

- [ ] **Step 1: Write the failing helper tests** in `ECGTests/DatasetRunTests.swift` (a separate always-on suite `DatasetRunHelperTests`):
  - `commentsAreReadAsKeysAndValues`: `"# sampleRate=500\n# icd10=Q21.0;I34.0\nI\n0.1\n"` → `["sampleRate": "500", "icd10": "Q21.0;I34.0"]`.
  - `laterRecordsPairWithTheFirstOfTheirPatient`: `[("P1_E02.csv","P1"), ("P1_E01.csv","P1"), ("P2_E01.csv","P2"), ("P1_E03.csv","P1")]` → `[("P1_E01.csv","P1_E02.csv"), ("P1_E01.csv","P1_E03.csv")]`.
  - `aRunWritesOneRowPerFile`: a temp folder with two CSVs written by `ECGCSVWriter` from `syntheticVest()` (`# patient=P1` added) and one unreadable file → 3 rows (the unreadable one with `passed=false`, `failed_step=unreadable`), and the results file exists.
- [ ] **Step 2: Run them to verify they fail.** Run `-only-testing:ECGTests/DatasetRunHelperTests`. Expected: build error.
- [ ] **Step 3: Implement `DatasetRun`, the gated suite and `scripts/wfdb_to_csv.py`.**
  - Smoke-test the script:
    1. `python3 -m venv ~/Datasets/ZZU-pECG/.venv && ~/Datasets/ZZU-pECG/.venv/bin/pip install wfdb`.
    2. Convert 3 ZZU records into a temp folder with `--limit 3`.
    3. Parse them with `ECGCSVParser` via the gated suite (set `TEST_RUNNER_DATASET_CSV_DIR` to that folder).
- [ ] **Step 4: Run the tests.** Run `-only-testing:ECGTests/DatasetRunHelperTests`, then `-only-testing:ECGTests`. Expected: pass, and the gated suite is skipped.
- [ ] **Step 5: Commit.** Commit only the script and the tests: `git commit -m "Add a WFDB-to-CSV converter and a dataset run for the signal check and rules"`

---

### Task 7: Run ZZU pECG through the pipeline

No code commits. The outputs live in `~/Datasets/ZZU-pECG/`.

- [ ] **Step 1: Convert the two groups** with the Task 6 script:
  - **CHD:** `--icd-prefix Q2 --limit 300`, all of each chosen patient's records, into `~/Datasets/ZZU-pECG/csv/chd`.
  - **No cardiovascular diagnosis:** `--no-cardio --limit 300 --seed 1`, into `~/Datasets/ZZU-pECG/csv/none`.
- [ ] **Step 2: Run the gated suite** once per folder. Each writes `dataset-results.csv` into its folder:
  ```bash
  TEST_RUNNER_DATASET_CSV_DIR=$HOME/Datasets/ZZU-pECG/csv/chd xcodebuild test … -only-testing:ECGTests/DatasetRunTests
  TEST_RUNNER_DATASET_CSV_DIR=$HOME/Datasets/ZZU-pECG/csv/none xcodebuild test … -only-testing:ECGTests/DatasetRunTests
  ```
- [ ] **Step 3: Write the findings to `~/Datasets/ZZU-pECG/RESULTS.md`:**
  - both summaries;
  - the 5 most common failed steps and the lead behind each;
  - the heart-rate range per group;
  - what the rules said for repeat recordings;
  - anything surprising, for example many recordings shorter than the 25 s check minimum (the check requires 25 s, and ZZU recordings run 5–120 s).

---

### Task 8: Verify on the Simulator and leave the app running

- [ ] **Step 1: Run the full suite.** Run without `-only-testing`. Expected: `TEST SUCCEEDED`.
- [ ] **Step 2: Check persistence by hand** with a throwaway UI test. Don't commit it.
  1. Launch **without** `-uiTesting`, so the on-disk store is used.
  2. Pick the demo child from the facilitator panel.
  3. Make one vest recording and note its time.
  4. `app.terminate()`, then `app.launch()` again.
  5. Expect the history to still show that recording, and the doctor's recording screen to show its waveform.
- [ ] **Step 3: Export.** In the same throwaway test, tap `doctor.exportRecording` and `doctor.exportAll`. Expect the share sheet each time, and save screenshots to `~/Desktop/ECG export check/`.
- [ ] **Step 4: Leave it running.** Delete the throwaway test, install the app and launch it with no arguments (the saved data now includes the demo child and the recording), then open DeviceHub.
