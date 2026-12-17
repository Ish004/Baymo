# The Vest Live, or a CSV File — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The app takes an ECG two ways: the vest live, or a CSV file the parent picks in Files. Apple Watch is hidden behind one flag, with all its code kept.

**Architecture:**
- A new device case `otherDevice` and a new optional source capability `ECGFileChoosing`, with a `ChosenFileECGSource` behind it. The flow keeps following capabilities.
- `DemoStore.offeredDevices` decides which devices any screen lists. A constant plus the `-appleWatch` launch argument decide whether Apple Watch is among them.

**Tech Stack:** Swift 5 mode, SwiftUI (`fileImporter`, `fileExporter`), Swift Testing, XCUITest.

**Spec:** `docs/superpowers/specs/2026-10-23-vest-live-and-csv-file-design.md`

## Global Constraints

- **Toolchain:** Xcode 27.1, iOS 27, `SWIFT_VERSION = 5.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, approachable concurrency on. Pure types are `nonisolated`.
- **Project file:** don't edit `project.pbxproj`. New files in `ECG/`, `ECGTests/` and `ECGUITests/` are picked up automatically.
- **Commits:** author danilmvv (already configured), with no `Co-Authored-By` or other trailers.
- **Apple Watch stays in the code:**
  - Don't delete any Apple Watch type, case, copy, guide, test or the HealthKit entitlement.
  - Every `switch` over `RecordingDevice` lists every case. Never use `default:`.
- **UI:**
  - Parents never see waveforms or reasons.
  - Existing accessibility identifiers stay, except that `testVestFileWithALooseElectrode` is replaced (Task 3).
  - New ids: `device.otherDevice`, `flow.chooseFile`, `check.chooseAnotherFile`, `facilitator.saveSamples`.
- **Copy for files:** take it verbatim from the spec's table in section 3. It is placeholder copy about handling files, not clinical wording.
- **Running tests:**
  ```bash
  SIM=61136236-B8AE-4F1D-A23B-26CFF94A05B8
  xcrun simctl bootstatus $SIM -b > /dev/null
  xcodebuild test -project ECG.xcodeproj -scheme ECG -destination "platform=iOS Simulator,id=$SIM" \
    -derivedDataPath build/DerivedData -parallel-testing-enabled NO \
    -only-testing:ECGTests/<Suite> 2>&1 | grep -E "error:|passed|failed|TEST (SUCCEEDED|FAILED)" | tail -40
  ```
  - Use `-only-testing:ECGTests` for all unit tests (159 pass today, 1 skipped) and `-only-testing:ECGUITests` for the UI tests (16 today).
  - Run only one of *our* xcodebuild processes at a time. Two long-running `AgentDeviceRunnerUITests` xcodebuild processes belong to something else: leave them alone.
  - If a run hangs at "Waiting for simulator": kill only your own xcodebuild, `xcrun simctl shutdown $SIM`, wait for `Shutdown`, then boot it with `bootstatus -b`.

## Review Focus

1. **A file that isn't an ECG** (empty, binary, or a CSV with no lead columns): "File read" fails with a reason; nothing crashes. Covered in Task 2 by `unreadableFilesFailToPrepare`.
2. **A 5-minute, 3-lead file (150,000 rows):** it loads, and parsing runs off the main thread. Covered in Task 2 by `aFiveMinuteFileLoads`.
3. **A file with one lead only** (lead I): it is checked and passes like any clean recording. Covered in Task 2 by `aSingleLeadFileIsChecked`.
4. **Choose another file after a failed check:** the check runs on the new file, not the old one. Covered in Task 2 by `choosingAnotherFileReadsTheNewOne`.
5. **The parent cancels the Files picker,** on Get ready or after a failed check: nothing changes, and a failure stays on screen. UI tests can't drive the system picker, so the controller checks this by hand after Task 4 (see "Final check by hand").

---

### Task 1: Devices, offered devices and file copy

**Files:**
- Modify: `ECG/Model/Models.swift`
  - `RecordingDevice`: the `otherDevice` case, `appleWatchEnabled`, `offered(appleWatch:)`.
  - `ReadyItem` and `SignalLayer`: `otherDevice` cases.
- Modify: `ECG/Signal/RecordingQualityCheck.swift` (`QualityReport.duration`, `isTooShort`)
- Modify: `ECG/Signal/ECGSource.swift` (`SourceMode` for `otherDevice`, and the vest simulated-only)
- Modify: `ECG/Model/DemoStore.swift` (`offeredDevices`, `chosenDevice`, `-appleWatch`)
- Modify only to add `otherDevice` cases so the app compiles; behaviour comes in Tasks 3 and 4:
  - `HomeView.swift`, `GetReadyView.swift`, `RecordingFlow.swift`, `RecordingCheckView.swift`, `BaselineView.swift`, `FacilitatorPanel.swift`;
  - use the spec's wording where it gives one.
- Test: `ECGTests/DeviceTests.swift` (new)

**Interfaces:**
- **Produces:**
  - `RecordingDevice.otherDevice`: raw value `"otherDevice"`, title "Other device", symbol `doc.text.fill`.
  - `nonisolated static let appleWatchEnabled = false` and `static func offered(appleWatch: Bool) -> [RecordingDevice]`, returning `[.vest, .otherDevice]` or `[.vest, .appleWatch, .otherDevice]`.
  - `DemoStore.offeredDevices: [RecordingDevice]`:
    - defaults to `offered(appleWatch: appleWatchEnabled)`;
    - `makeForLaunch` sets it to `offered(appleWatch: appleWatchEnabled || arguments.contains("-appleWatch"))`.
  - `DemoStore.chosenDevice: RecordingDevice`, computed: `preferredDevice` when offered, otherwise `.vest`. `preferredDevice` keeps its saved value.
  - `QualityReport.duration: TimeInterval`, set from the recording, and `var isTooShort: Bool { duration < RecordingQualityCheck.minimumDuration }`.
  - `SignalLayer.problem(for:stage:childName:electrodes:shortRecording: TimeInterval? = nil)`:
    - for `otherDevice` it returns the spec's file copy, ignoring the stage;
    - for `(.electrodes, .otherDevice)` with `shortRecording` set, it returns the too-short copy with the whole seconds;
    - other devices ignore `shortRecording`.
  - `SignalLayer.title(for: .otherDevice)`: "File read", "Heartbeat found", "Every lead clear".
  - `SourceMode`:
    - `available(for: .vest) == [.simulated]` and `available(for: .otherDevice) == [.file]`; Apple Watch is unchanged;
    - `platformDefault(for: .otherDevice) == .file`;
    - `title(for:)` covers `otherDevice`.

- [ ] **Step 1: Write the failing tests** in `ECGTests/DeviceTests.swift` (`@MainActor struct DeviceTests`):
  - **`appleWatchIsHiddenByDefault`:**
    - `RecordingDevice.offered(appleWatch: false) == [.vest, .otherDevice]`;
    - `DemoStore().offeredDevices == [.vest, .otherDevice]`.
  - **`theLaunchArgumentOffersAppleWatch`:**
    - `DemoStore.makeForLaunch(arguments: ["-uiTesting", "-appleWatch"]).offeredDevices == [.vest, .appleWatch, .otherDevice]`;
    - without `-appleWatch` the list has no `.appleWatch`.
  - **`aSavedAppleWatchPreferenceFallsBackToTheVest`:**
    1. Create an on-disk store in a temp folder, as `StorePersistenceTests` does, and set `preferredDevice = .appleWatch`.
    2. Reopen it with `start: nil`.
    3. Expect `preferredDevice == .appleWatch` and `chosenDevice == .vest`.
    4. Set `offeredDevices` to include the watch and expect `chosenDevice == .appleWatch`.
  - **`theVestIsSimulatedOnly`:** `SourceMode.available(for: .vest) == [.simulated]`.
  - **`aShortRecordingIsTooShort`:**
    - `RecordingQualityCheck.evaluate(syntheticVest(seconds: 15)).isTooShort == true`, and its `failedLayer == .electrodes`;
    - `evaluate(syntheticVest(seconds: 30)).isTooShort == false`.
  - **`fileProblemsNeverNameVestElectrodes`:**
    - `SignalLayer.electrodes.problem(for: .otherDevice, stage: .recording, childName: "Ish", electrodes: [])`: its reason is "Part of the recording isn't clear enough to read." and its fix doesn't contain "Electrode";
    - with `shortRecording: 15.4` the reason is "This recording is only 15 seconds long."
- [ ] **Step 2: Run `-only-testing:ECGTests/DeviceTests`.** Expected: it fails to compile (no `otherDevice`).
- [ ] **Step 3: Implement the interfaces above.**
  - Add `otherDevice` to every exhaustive switch the compiler reports.
  - Use generic wording where `otherDevice` never reaches the switch: the `ReadyItem` titles, details and symbols, and the `RecordingFlowView` guide, which has no guide for files and advances at once.
  - Keep the `-vestSource` launch argument for now; Task 3 removes it.
- [ ] **Step 4: Run all unit tests** with `-only-testing:ECGTests`. Expected: all pass, including the new suite. `theLaunchArgumentLoadsASample` and `aVestFileGoesStraightToTheCheck` still pass, because they set modes directly.
- [ ] **Step 5: Commit:** "Add the other-device case and hide Apple Watch behind one flag".

### Task 2: The chosen-file source

**Files:**
- Modify: `ECG/Signal/ECGSource.swift` (`ECGFileChoosing`, `SourceCapabilities.choosesFile`)
- Create: `ECG/Signal/ChosenFileECGSource.swift`
- Modify: `ECG/Model/DemoStore.swift`
  - `makeSource(for: .otherDevice)` returns a fresh `ChosenFileECGSource`, whatever `sourceModes` says.
  - `sampleToPick` and `-pickSample`.
- Modify: `ECG/Features/Recording/RecordingFlow.swift` (`start(with:store:guided:file:)`, `chooseFile(_:)`)
- Test: `ECGTests/ChosenFileSourceTests.swift` (new); update the capability expectations in `ECGTests/ECGSourceTests.swift` and `RecordingFlowTests.swift`.

**Interfaces:**
- **Consumes:** `RecordingDevice.otherDevice` (Task 1).
- **Produces:**
  - `protocol ECGFileChoosing: ECGSource { var chosenFile: URL? { get set } }`.
  - `SourceCapabilities(reportsStatus:controlsRecording:choosesFile:)`, with `choosesFile` defaulting to `false` in the initializer so existing call sites compile. `capabilities` sets it from `self is any ECGFileChoosing`.
  - `final class ChosenFileECGSource: ECGFileChoosing`:
    - `device == .otherDevice`;
    - `init(file: URL? = nil)`;
    - `prepare()` throws `noFileChosen` without a file. Otherwise it reads the file off the main thread with `LoadedRecording.read(from:device: .otherDevice)` and keeps the recording. A non-`ECGSourceError` parser error becomes `unreadableFile(error.localizedDescription)`;
    - setting `chosenFile` drops the kept recording;
    - `nextRecording(after:timeout:)` returns the kept recording with a new `id` and `startDate = .now`, or nil before a successful `prepare()`.
  - `DemoStore.sampleToPick: SampleRecording?`, set by `-pickSample <rawValue>` in `makeForLaunch`.
  - `RecordingFlow.start(with device: RecordingDevice, store: DemoStore, guided: Bool, file: URL? = nil)` sets the file on an `ECGFileChoosing` source before appending the first step.
  - `RecordingFlow.chooseFile(_ url: URL)` replaces the current source's file, for "Choose another file".

- [ ] **Step 1: Write the failing tests** in `ECGTests/ChosenFileSourceTests.swift` (`@MainActor struct ChosenFileSourceTests`). Write test files to a fresh temp folder; use `Bundle.main.url(forResource: "sample-normal", withExtension: "csv")` for the samples.
  - **`noFileFailsToPrepare`:** `prepare()` throws `ECGSourceError.noFileChosen`.
  - **`aSampleIsReadAsANewRecordingEachTime`:**
    1. Choose `sample-normal.csv`, call `prepare()`, and take two `nextRecording` results.
    2. Both have device `.otherDevice`, leads `[.i, .ii, .v1]` and different ids.
    3. `RecordingQualityCheck.evaluate` of one has `failedLayer == nil`.
  - **`unreadableFilesFailToPrepare`:** for each of these contents, `prepare()` throws `ECGSourceError.unreadableFile`:
    - an empty file;
    - 1 KB of bytes `0xFF 0xD8 …` (not text);
    - `"name,age\nIsh,4\n"`.
  - **`aFiveMinuteFileLoads`:**
    1. Write `ECGCSVWriter.csv(for: syntheticVest(seconds: 300), entry: nil)`, then `prepare()` and `nextRecording`.
    2. Each stored lead has 150,000 samples (the synthetic vest runs at 500 Hz).
  - **`aSingleLeadFileIsChecked`:** a CSV with `# sampleRate=500` and only the `I` column of `syntheticVest(seconds: 30)` gives a recording whose quality `failedLayer == nil` and `bestLead == .i`.
  - **`choosingAnotherFileReadsTheNewOne`:**
    1. Choose `sample-loose.csv`, prepare it, and take its recording: it fails the check.
    2. Set `chosenFile` to `sample-normal.csv`, prepare, and take the recording again: it passes.
  - **`onlyTheFileSourceChoosesFiles`:**
    - `ChosenFileECGSource().capabilities == SourceCapabilities(reportsStatus: false, controlsRecording: false, choosesFile: true)`;
    - `SimulatedVestSource(settings: { SimulationSettings() }).capabilities.choosesFile == false`;
    - `FileECGSource(device: .appleWatch, file: nil).capabilities.choosesFile == false`.
  - **`aPickedFileGoesStraightToTheCheck`:**
    - `RecordingFlow().start(with: .otherDevice, store: DemoStore(), guided: false, file: url)`;
    - the path is `[.check]`, the source is a `ChosenFileECGSource`, and its `chosenFile == url`.
  - **`theLaunchArgumentPicksASample`:** `DemoStore.makeForLaunch(arguments: ["-uiTesting", "-pickSample", "sample-loose"]).sampleToPick == .looseElectrode`.
- [ ] **Step 2: Run `-only-testing:ECGTests/ChosenFileSourceTests`.** Expected: compile failure.
- [ ] **Step 3: Implement the interfaces above.** Read the file in a detached task or a `nonisolated` async function, so a 5-minute file never blocks the main actor.
- [ ] **Step 4: Run all unit tests.** Expected: all pass.
- [ ] **Step 5: Commit:** "Add a source for a CSV file the parent picks".

### Task 3: The parent's file path, and Apple Watch out of Get ready

**Files:**
- Modify: `ECG/Features/Recording/GetReadyView.swift`
- Modify: `ECG/Features/Recording/RecordingCheckView.swift`
- Modify: `ECG/Features/Home/HomeView.swift` (reads `chosenDevice`)
- Modify: `ECG/Model/DemoStore.swift` (remove the `-vestSource` argument)
- Modify: `ECGTests/RecordingFlowTests.swift` (remove `theLaunchArgumentLoadsASample`)
- Test: `ECGUITests/ECGUITests.swift`

**Interfaces:**
- **Consumes:**
  - `offeredDevices` and `chosenDevice` (Task 1);
  - `choosesFile`, `RecordingFlow.start(…file:)`, `RecordingFlow.chooseFile(_:)` and `sampleToPick` (Task 2).
- **Behaviour (spec section 3):**
  - **Get ready:**
    - cards come from `store.offeredDevices`, and the selection is `store.chosenDevice`;
    - with a file source (`store.capabilities(for:).choosesFile`) there is no guide card and no checklist, only the spec's one card;
    - the action is **Choose file** (`flow.chooseFile`). It opens `fileImporter` for `[.commaSeparatedText, .plainText]`; with `store.sampleToPick` set it uses that sample's bundle URL instead;
    - a pick calls `flow.start(with: .otherDevice, store:, guided: false, file:)`; Cancel does nothing.
  - **The check screen for a file source:**
    - the spec's intro and waiting note;
    - no `SensorDiagram`;
    - the failure action is **Choose another file** (`check.chooseAnotherFile`). It opens the picker, or the sample with `sampleToPick`; a pick calls `flow.chooseFile(url)` and runs the check again;
    - the ready card has no "take it off" line;
    - the problem passes `shortRecording: report.isTooShort ? report.duration : nil`.
  - **Home:** the label for `otherDevice` is "With another device, as a CSV file".

- [ ] **Step 1: Write the failing UI tests** in `ECGUITests.swift`:
  - **`testRecordingFromAFile`:**
    1. `launch(extraArguments: ["-pickSample", "sample-normal"])`, then tap `home.start`.
    2. Tap `device.otherDevice`: expect `flow.chooseFile`, with no `ready.position` and no `device.appleWatch`. Snapshot `44-get-ready-file`.
    3. Tap `flow.chooseFile`: `check.continue` appears within 10 s. Snapshot `45-file-check-passed`.
    4. Tap it: `result.done` appears and "No change" exists.
  - **`testRecordingFileWithALooseElectrode`** replaces `testVestFileWithALooseElectrode`:
    1. Launch with `-pickSample sample-loose`, then tap Other device and Choose file.
    2. `check.chooseAnotherFile` appears within 10 s, with the static text "Part of the recording isn't clear enough to read."
    3. No static text begins with "Electrode 2,". Snapshot `43-file-loose`.
  - **The Apple Watch tests:** `testAppleWatchRecording` and `testDoctorAccessAndHandBack` launch with `["-appleWatch", "-simulatedWatch"]`.
  - **The everyday vest test:** in `testEverydayRecordingWithVest`, after Get ready shows, `XCTAssertFalse(app.buttons["device.appleWatch"].exists)`.
- [ ] **Step 2: Run the two new UI tests** (`-only-testing:ECGUITests/ECGUITests/testRecordingFromAFile` and `…/testRecordingFileWithALooseElectrode`). Expected: they fail, because there is no `device.otherDevice` card.
- [ ] **Step 3: Implement the behaviour above,** remove `-vestSource` and its unit test, and fix the copy in `RecordingCheckView`'s comments that names Apple Watch as a main path.
- [ ] **Step 4: Run all unit tests and all UI tests.** Expected: all pass. That makes 17 UI tests: one is replaced and one is new.
- [ ] **Step 5: Commit:** "Let parents record from a CSV file, and take Apple Watch out of Get ready".
### Task 4: The doctor's baseline from a file, and the facilitator panel

**Files:**
- Modify: `ECG/Features/Doctor/BaselineView.swift`
- Modify: `ECG/Features/Facilitator/FacilitatorPanel.swift`
- Test: `ECGUITests/ECGUITests.swift`

**Interfaces:**
- **Consumes:** `offeredDevices`, `choosesFile`, `ChosenFileECGSource.chosenFile`, `sampleToPick`, `SampleRecording`.
- **Behaviour (spec sections 3 and 4):**
  - **`BaselineRecorderView`:**
    - the picker lists `store.offeredDevices`, starting at `.vest`;
    - for a file source: the ready text "Choose the CSV file recorded at the clinic.", the button **Choose file** (`baseline.start`), and the picker or `sampleToPick`. A pick sets `chosenFile` on the source and enters `.waiting`, which shows "Reading the file…";
    - a problem's button is **Choose another file**: it opens the picker again, and a pick runs the fetch again;
    - a failed check uses `SignalLayer.problem(for: .otherDevice, …)`'s reason and fix;
    - the footer drops "To test with Apple Watch, record a Watch baseline first." unless `.appleWatch` is offered.
  - **`FacilitatorPanel`:**
    - data sections only for offered devices with more than one `SourceMode` (so, by default, none; with `-appleWatch`, the watch's). The vest's simulated footer moves into the scenario section's footer;
    - a new **Sample files** section with **Save sample files to Files…** (`facilitator.saveSamples`). It uses `fileExporter` with the three bundled CSVs as documents of type `.commaSeparatedText`, keeping their file names. A small `FileDocument` wrapper that reads a bundle URL is enough.

- [ ] **Step 1: Write the failing UI test `testDoctorTakesABaselineFromAFile`:**
  1. `launch(extraArguments: ["-pickSample", "sample-normal"])`, then `openDoctorAccess()` and `doctor.baseline`.
  2. Tap "Record new baseline", then the "Other device" segment, then `baseline.start`.
  3. `baseline.use` appears within 10 s; tap it.
  4. A static text containing "lead II (Other device)" appears. Snapshot `74-doctor-file-baseline`.
- [ ] **Step 2: Run it.** Expected: it fails, because there is no "Other device" segment.
- [ ] **Step 3: Implement the behaviour above.**
- [ ] **Step 4: Extend `testFacilitatorPanelOpensFromLongPress`:**
  - `facilitator.saveSamples` exists;
  - `facilitator.source.vest` doesn't.
- [ ] **Step 5: Run all unit tests and all UI tests.** Expected: all pass (18 UI tests).
- [ ] **Step 6: Commit:** "Take a baseline from a file, and save sample files from the facilitator panel".
### Task 5: The ML team's document (controller, with the Claude Docs connector)

The controller does this one, not an implementer: the document lives in Claude Docs at https://claude.ai/artifact/GHZFRZmDKJPbxJtiA2988s.

- [ ] Apply spec section 6.
  - Read the doc and its flow diagram, and replace each Apple Watch mention listed there.
  - Make every replace with the `ifHash`/`ifRev` guards.
  - Keep the ZZU section and section 1 as they are.
- [ ] Read the doc back and confirm that no "Apple Watch", "watch" or "HealthKit" remains, except one sentence saying Apple Watch support is paused and can return through the same interface.

### Final check by hand (controller, after Task 4)

On the Simulator, with a normal build and no launch arguments:
1. Facilitator panel → **Save sample files to Files…** → On My iPhone.
2. Get ready → Other device → **Choose file**:
   - cancel once, and Get ready stays;
   - then pick `sample-loose.csv`: the check fails at "Every lead clear";
   - cancel **Choose another file** once, and the failure stays;
   - then pick `sample-normal.csv`: the result is No change.
3. Pick `sample-irregular.csv` in a second recording. The result is Abnormal, and the history shows both recordings.
4. Doctor → Baseline → Record new baseline: the device picker shows ECG vest and Other device only.
