# Saved Data, Reminder Fix, CSV Export and Dataset Runs — Design

Date: 2026-10-21
Builds on: `2026-10-19-ecg-data-interface-design.md`

## 1. Purpose

Four pieces of work that need nobody else's input:

1. **Saved data.** Everything a family and the doctor rely on survives relaunching the app.
2. **Reminder tap.** Tapping a reminder no longer crashes the app.
3. **CSV export.** The doctor can export one recording, or all of them, in the CSV format the app already imports. The ML team gets the same data the app analyses, with outcomes.
4. **Dataset runs.** A script turns WFDB records (ZZU, PhysioNet) into our CSV, and a test runs a folder of CSVs through the signal check and the rules. The first run uses ZZU pECG and its results go into the ML team's document.

Out of scope: testing on a real iPhone and Apple Watch, the real BLE vest adapter, the ML model.

### Success criteria

- Relaunching the app shows the same child, schedule, baseline, history, notes and settings. A new recording is still there after a relaunch, waveform included.
- The doctor PIN lives in the Keychain, not in the app's data.
- Unit tests and UI tests never touch the saved data on the device.
- Tapping a reminder banner opens the recording flow. A test fails if the crash comes back.
- An exported recording, imported again, gives the same leads and samples to 4 decimal places.
- `recordings.csv` lists every recording with its status, heart rate, signs and note.
- The dataset run reports, for every CSV: whether it passes the signal check, which step failed, the heart rate and the best lead. For children with several recordings, it also reports what the rules say about each later one against the first.

## 2. Saved data

### Approach

SwiftData stores the data; `DemoStore` stays the one object the screens talk to. The screens keep reading and binding value types (`store.child`, `store.baseline`, `store.recordings`), so they don't change. `DemoStore` writes every change through to SwiftData as it happens and reads everything back at launch.

### What is stored

| Model | One per | Holds |
| --- | --- | --- |
| `CarePlanRecord` | app | The child's profile (name, birth date, condition, care team, schedule, length, position), the baseline (date, heart rate, source, device, and its recording), set-up done, preferred device, the first-3 guide counter, snoozed-until, failed PIN attempts, PIN locked-until |
| `RecordingRecord` | recording | id, date, length, status, heart rate, reasons, note, signs, device, analyzer version, and the recording itself |

- **Signals.** Recordings are stored as external storage (`@Attribute(.externalStorage)`), encoded compactly: each lead's samples as raw Float32 bytes instead of a list of numbers. A 5-minute vest recording (3 leads at 500 Hz) is about 1.8 MB; two a day come to about 110 MB a month.
- **Loading the signal.** The history list doesn't load signals. The doctor's recording screen and the export load a recording's signal when they need it. `RecordingEntry` therefore no longer carries the signal; `store.recording(for:)` returns it.
- **PIN.** The doctor PIN is in the Keychain. If none is stored, it is the clinic default, 1234.
- **Not stored.** The facilitator settings (scenario, loose electrode, recording length, data sources, loaded files, recording due now) and the pending reminder start.
- **Versioning.** The models sit in a versioned schema (`SchemaV1`) with a migration plan, so later changes can migrate instead of wiping data.
- **Protection.** The store uses iOS file protection (encrypted until the phone is first unlocked after a restart).

### When the app starts

| Launch | Data |
| --- | --- |
| Normal | Load the saved data; if there is none, start at the first clinic visit and save that |
| `-uiTesting` | In memory only; nothing saved, nothing loaded |
| `-skipSetup` | The demo child, replacing what is saved (in UI tests this is in memory) |
| Unit tests (`DemoStore()`) | In memory only |

The facilitator's "Start from the first clinic visit", "Skip to Home with the demo child" and "Reset demo data" replace the saved data.

## 3. Reminder tap

Tapping a reminder banner crashes the app, as recorded since 2026-10-16. The fix starts by finding the cause: reproduce with a reminder from the facilitator panel and read the crash report, rather than guessing. A regression test covers the path that crashed (the delegate's response handling, called the way the system calls it), and the UI flow is checked by hand on the Simulator.

## 4. CSV export

### One recording

The same format the app imports, with the outcome in comment lines:

```
# sampleRate=500
# units=mV
# device=Simulated vest
# start=2026-10-21T08:03:00Z
# status=unsure
# heartRate=122
# analyzer=Prototype rules 0.2
# signs=tiresQuickly
I,II,V1
0.0123,0.0341,-0.0102
…
```

Stored leads only, 4 decimal places, mV. The importer ignores comment keys it doesn't know, so the file reads back as a recording.

### All recordings

A folder of one CSV per recording plus `recordings.csv`:

| Column | Example |
| --- | --- |
| `file` | `2026-10-21_0803_a1b2c3.csv` |
| `start` | `2026-10-21T08:03:00Z` |
| `device` | `vest` |
| `device_model` | `Simulated vest` |
| `duration_s` | `30` |
| `status` | `unsure` |
| `heart_rate` | `122` |
| `analyzer` | `Prototype rules 0.2` |
| `signs` | `tiresQuickly;breathing` |
| `note` | `"Seemed more tired than usual"` |

The folder is shared as one zip.

### Where

Doctor mode only, since parents never see waveforms or reasons:

- an Export button on the doctor's recording screen (one CSV);
- "Export all recordings" on the doctor screen (the zip).

Both use the system share sheet.

## 5. Dataset runs

- **`scripts/wfdb_to_csv.py`.** Converts WFDB records to our CSV with the `wfdb` Python package (installed in a virtual environment outside the repo).
  - Leads: I, II and V1 by default.
  - Comment lines: the record name and, for ZZU, the patient, age in days, sex and ICD-10 codes from `AttributesDictionary.csv`.
  - Filters: by ICD-10 prefix and a record limit.
- **`ECGTests/DatasetRunTests.swift`.**
  - Runs only when `DATASET_CSV_DIR` is set; it is skipped in normal runs.
  - Reads every CSV in that folder and runs the signal check and the rules on each.
  - For a patient with several recordings, the first one acts as the baseline for the later ones.
  - Writes `dataset-results.csv` next to the input and prints a summary.
- **The ZZU run.**
  - Download ZZU pECG (about 4 GB, a two-part zip) to `~/Datasets/ZZU-pECG`, outside the repo.
  - Convert a sample: about 300 congenital-heart-disease records (ICD-10 Q2x, all their patients' repeat recordings included) and about 300 records without a cardiovascular diagnosis.
  - Run the test, and summarise the pass rate, failed steps, heart rates and the rules' statuses by group in the ML team's document.
- **Data rules.**
  - No ZZU data enters git.
  - The ZZU data is CC BY 4.0 (figshare), so use with attribution is allowed; the Scientific Data article itself is CC BY-NC-ND 4.0.

## 6. Verification

- **Unit tests:**
  - a store saved to an on-disk container in a temporary folder and reopened gives back the same child, baseline (with signal), recordings, notes and settings;
  - the compact signal encoding round-trips exactly;
  - the PIN reads and writes through a Keychain store, and the in-memory variant is used in tests;
  - a reset replaces saved data;
  - CSV export → import round trip; `recordings.csv` columns and quoting;
  - the reminder response handling;
  - the dataset test is skipped without `DATASET_CSV_DIR`.
- **UI tests:** the 14 existing tests pass unchanged (in memory).
- **By hand on the Simulator:**
  - make a recording, relaunch, and check it is still there with its waveform;
  - tap a reminder;
  - export a recording.
