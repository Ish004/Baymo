# Two Ways In: the Vest Live, or a CSV File — Design

Date: 2026-10-23
Builds on: `2026-10-19-ecg-data-interface-design.md` and `2026-10-21-persistence-export-datasets-design.md`

## 1. Purpose

The app takes an ECG in two ways only:

1. **The vest, live.** As now: the app connects, checks the electrodes before recording, counts down, records in real time, checks the whole recording and shows the result.
2. **A CSV file from any other device (generic).** The device records on its own. The parent saves the CSV in Files, picks it in the app, and the app checks and analyses the whole recording, the same way it checks the vest's.

Apple Watch leaves the main flow. Its code stays, because we may want it back. Bringing it back must take one line, not a rewrite.

### Success criteria

- Get ready offers two cards: **ECG vest** and **Other device**. No Apple Watch card.
- With Other device, the parent taps **Choose file**, picks a CSV in Files, and gets the same three-step signal check and the same result as with the vest.
- The doctor can take a baseline from the vest or from a CSV file.
- Every Apple Watch source, guide, text and test is still in the code and still compiles. One constant turns Apple Watch back on for everyone. The `-appleWatch` launch argument turns it on for one run, and the existing Apple Watch UI tests run that way.
- All unit and UI tests pass.

### Out of scope

- Deleting Apple Watch code, or the HealthKit entitlement and usage text. Health permission is never asked while Apple Watch is hidden, because only the Health source's `prepare()` asks.
- Files arriving by themselves: "Open in", AirDrop, a share sheet from another app, or a device syncing in the background.
- Checking whether a file is new: duplicate files, or a file recorded days ago. Every picked file counts as a new recording, dated when it is checked, as the facilitator's files are today.
- The real BLE vest adapter and the ML model.
- The `isProtectedDataAvailable` launch-check regression on this branch. That is a separate decision for the user.

## 2. Devices

`RecordingDevice` gains a case for the generic path:

| Case | Raw value | Title | Symbol | Card caption |
| --- | --- | --- | --- | --- |
| `vest` | `vest` | ECG vest | `tshirt.fill` | About N min |
| `appleWatch` | `appleWatch` | Apple Watch | `applewatch` | About 1 min |
| `otherDevice` | `otherDevice` | Other device | `doc.text.fill` | CSV file |

- **Which devices are offered.**
  - A static constant (`RecordingDevice.appleWatchEnabled = false`) and the `-appleWatch` launch argument decide whether Apple Watch is offered.
  - `DemoStore.offeredDevices` holds the result at launch: `[.vest, .otherDevice]`, or `[.vest, .appleWatch, .otherDevice]` with the watch on.
  - Every place that lists devices for a choice uses `offeredDevices`, not `RecordingDevice.allCases`: Get ready, the doctor's baseline picker and the facilitator's data sections.
- **A saved preference for a hidden device.** If the saved `preferredDevice` isn't offered (a phone that last used Apple Watch), the app uses the vest.
- **History is unchanged.** Recordings saved from Apple Watch still show "Apple Watch".
- **Exhaustive switches.**
  - Every `switch` over `RecordingDevice` gets an `otherDevice` case. No `default:` that would hide the watch's cases.
  - Where `otherDevice` never reaches a switch (the device guide, Get ready's checklist items), give generic wording. Don't trap.
- **Storage and export.** The device is stored as its raw string, so no migration is needed. CSV export writes `otherDevice` in the `device` column.

## 3. The file path

### Source

A new optional capability sits next to `ECGStatusReporting` and `ECGRecordingControl`:

```swift
/// Optional: the parent picks the recording as a file. The flow then shows the Files picker.
protocol ECGFileChoosing: ECGSource {
    /// The file the parent picked. Setting it starts a new attempt.
    var chosenFile: URL? { get set }
}
```

- `SourceCapabilities` gains `choosesFile: Bool`.
- `ChosenFileECGSource: ECGFileChoosing`, with device `otherDevice`, is what `makeSource(for: .otherDevice)` returns. It ignores `sourceModes`.
- `prepare()`:
  - throws `ECGSourceError.noFileChosen` without a file;
  - otherwise reads and parses the file off the main thread, with `LoadedRecording.read(from:device:)` and its security-scoped access;
  - throws `unreadableFile(reason)` with the parser's reason when the file can't be read.
- `nextRecording` returns the parsed recording with a new `id`, device `otherDevice` and `startDate` = now. It has no status and no recording control.
- The flow follows capabilities as it does today. The step after Get ready for a file source is `.check`: no guide, no live check, no countdown.
- **File format:** the app's own CSV, as the parser reads it today (section 1 of the ML document). No parser changes; other formats fail at "File read" with the parser's reason. When RCBE's or another device's real export differs, the importer is adapted then, against a real file.

### What the parent sees

**Get ready with Other device selected:**
- No step-by-step guide (the device is unknown) and no "Before you start" checklist, because the recording already happened elsewhere.
- One card: "Record on your device, save the recording as a CSV file in Files, then choose it here."
- Action button: **Choose file**, with id `flow.chooseFile`. The Snooze button stays.
- `needsGuide(for: .otherDevice)` is always false.

**Choose file:**
- Opens the system Files picker for CSV and plain text.
- **Cancel** leaves the parent on Get ready.
- **A pick** starts the attempt with that file and opens Checking the ECG.

**Checking the ECG for a file:**

| Step | Row title | When it fails: reason | When it fails: fix |
| --- | --- | --- | --- |
| received | File read | The parser's reason, or "We couldn't read this file." | Choose the CSV file your device saved. |
| looksLikeECG | Heartbeat found | We can't see a clear heartbeat in this recording. | Record again on the device for at least 30 seconds, with {child} calm and still. Then choose the new file. |
| electrodes | Every lead clear | Part of the recording isn't clear enough to read. | Check the electrodes touch the skin, record again on the device, then choose the new file. |
| electrodes, recording too short | Every lead clear | This recording is only {N} seconds long. | Record again on the device for at least 30 seconds, then choose the new file. |

- **Too short.** The check's 25-second minimum sits in the electrodes step, so a clean 15-second file would otherwise be told to check its electrodes. `QualityReport` gains `isTooShort: Bool`, true when the recording is below `RecordingQualityCheck.minimumDuration`. The file copy uses it. The minimum stays 25 s; the advice says 30 for a margin. The vest's copy doesn't change: the app sets the vest's length.

- **Intro:** "We read the file and check it, so the result can be trusted."
- **Waiting note:** "Reading the file…"
- **No vest numbers.** Electrode numbers and the sensor diagram belong to the vest and aren't shown for a file.
- **When a step fails,** the action is **Choose another file**. It opens the picker again. A pick runs the check again on the new file; Cancel keeps the failure on screen.
- **When it passes:** a "Recording received" card with no "take it off" line, then **Continue** to the result, as on the watch path today.
- **Practice at the first clinic visit:** the same path, ending at Practice done.
- **The first clinic visit still pairs the vest** (my call). The clinic issues the vest; the file path is a second way to send recordings, not a replacement at set-up. The nurse step keeps "Pair the vest", and practice can use either card.

The copy above is a placeholder: it is about handling files, not clinical wording.

### The doctor's baseline

- The device picker in `BaselineRecorderView` lists `offeredDevices`.
- With Other device the ready text is "Choose the CSV file recorded at the clinic." The button is **Choose file**: it opens the picker, the check runs, and the doctor reviews the result as now.
- A problem offers **Choose another file**.
- The baseline footer drops its Apple Watch sentence while the watch is hidden.

## 4. Facilitator panel

- **Vest.**
  - `SourceMode.available(for: .vest)` becomes `[.simulated]`. Playing a file "as the vest" duplicates the new path, and the vest is live now.
  - With one option, the section shows no picker, only its footer.
  - The `-vestSource` launch argument goes.
- **Other device.**
  - No data section, because files come from the parent's pick.
  - A **Sample files** section with **Save sample files to Files…**. It opens the system save sheet (`fileExporter`) with the three bundled CSVs, so there is something to pick on the Simulator.
- **Apple Watch.** Its data section, with Health, Simulated and From file, is shown only while the watch is offered. `SourceMode.file` and `useSample`/`useFile` stay for it.

## 5. Tests

**Test seam:** the `-pickSample <sample>` launch argument. With it, **Choose file** and **Choose another file** skip the system picker and use that bundled sample's URL. UI tests can't drive the Files picker reliably.

**Unit tests:**
- Offered devices with the watch off and on.
- A saved `appleWatch` preference falls back to the vest while hidden.
- `ChosenFileECGSource`:
  - reads a bundled sample;
  - throws `noFileChosen` without a file;
  - throws `unreadableFile` on text that isn't a recording;
  - each `nextRecording` gets a new id and device `otherDevice`.
- `choosesFile` is true only for the file source.
- The step after the guide for the file source is `.check`.
- `SourceMode.available(for: .vest) == [.simulated]`.
- `isTooShort` is true for a clean 15-second recording and false for a clean 30-second one.

**UI tests:**
- New: a CSV recording passes. It uses `-pickSample sample-normal`: Other device → Choose file → the check passes → Continue → the result appears in history.
- `testVestFileWithALooseElectrode` becomes a file test with `-pickSample sample-loose`. The check fails at "Every lead clear" and offers Choose another file.
- `testAppleWatchRecording` and `testDoctorAccessAndHandBack` add `-appleWatch`.
- The everyday vest test asserts there is no `device.appleWatch` card.

**By hand on the Simulator:** save the samples to Files from the facilitator panel, then record with Other device by picking one.

## 6. The ML team's document

Update "ECG data flow and model contract" to the two inputs:
- the vest over BLE, live;
- a CSV file picked in Files from any other device.

Changes:
- **Remove Apple Watch** from the intro, the flow diagram, the source and field tables (`device`, `deviceModel`, `deviceInterpretation`), the check table, and section 3's lengths and lead mask example.
- **Reword branch 4** as one model with a lead mask (files may have fewer leads) against a three-lead model only.
- **Update the open question** about branch 4 to match.
- **Section 1 stays.** The research rig's CSV is still the shared format.
