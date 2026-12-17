# One Data Interface for Every ECG Device — Design

Date: 2026-10-19
Builds on: `2026-10-15-ecg-prototype-design.md` (variant A prototype)

## 1. Purpose

Every ECG reaches the app through the same interface, whatever recorded it: Apple Watch, the RCBE vest, a file, or a device we don't know about yet. A new device then needs only its own adapter. The screens, the signal check, the analysis and the history stay as they are.

### What we know about the devices

- **Apple Watch** records on the watch; the app reads the finished recording from Health. One channel, similar to lead I, with Apple's own rhythm classification.
- **RCBE vest** — updated 2026-10-21: research shows the vest streams over Bluetooth Low Energy, as binary notifications of 15 ECG samples each; the research rig saves what it receives as CSV. (The first version of this spec said the vest records and then transfers a file.) The interface covers both: a BLE adapter reports status and lets the app start the recording, like the simulated vest, and assembles the packets into one recording. Packet layout, sample rate, scaling, contact flags and the GATT UUIDs are still to come from RCBE.

### Success criteria

- The simulated vest, Apple Watch (Health and simulated) and CSV files all go through one `ECGSource` protocol, one signal check and one analyzer.
- The vest result comes from the analyzer running on a synthetic recording. `DemoData.vestResult` is gone.
- A CSV recording, chosen in the facilitator panel or bundled with the app, runs through the whole flow as the vest or as Apple Watch.
- The flow adapts to what the source can do: live check and in-app countdown when supported, "record on the device, then we fetch it" when not.
- The 13 existing UI tests pass; the only identifier change is `watch.continue` → `check.continue`. New unit tests cover the model, CSV parsing, the signal check, each analysis rule and every scenario end to end.

### Out of scope

A real Bluetooth adapter for the vest, persistence, the ML model, a different rule for children's high heart rates, the reminder-tap crash.

## 2. Data model

One recording type for every device. An adapter converts the device's data into it; nothing else in the app knows where the data came from.

```swift
/// Standard lead names. Adapters map device channels onto these.
enum ECGLead: String, Codable, CaseIterable {
    case i = "I", ii = "II", iii = "III", aVR, aVL, aVF, v1 = "V1"   // V2–V6 when a device needs them
}

/// One channel: a lead and its trace. `Waveform` stays as it is (samples in mV, sample rate).
struct ECGChannel: Codable, Sendable {
    var lead: ECGLead
    var waveform: Waveform
}

/// What the device concluded itself, when it does (Apple Watch does; the vest probably doesn't).
struct DeviceInterpretation: Codable, Sendable {
    var rhythm: DeviceRhythm   // sinusRhythm, atrialFibrillation, inconclusiveLow/High/PoorReading/Other, notSet
    var heartRate: Double?
}

struct ECGRecording: Identifiable, Codable, Sendable {
    let id: UUID
    var device: RecordingDevice                     // what the child wore: vest or appleWatch
    var deviceModel: String?                        // "Apple Watch Series 10", "RCBE vest v1", "sample.csv"
    var startDate: Date
    var channels: [ECGChannel]                      // 1 for the watch, several for the vest
    var deviceInterpretation: DeviceInterpretation?
    var electrodeContact: [Electrode: Bool]?        // when the device reports it

    func channel(_ lead: ECGLead) -> ECGChannel?    // derives III, aVR, aVL, aVF from I and II when missing
    var primaryChannel: ECGChannel                  // II, else I, else the first: heart rate and doctor view
    var duration: TimeInterval
}
```

Decisions:

- `RecordingDevice` keeps meaning what the child wore. Where the data came from (real device, simulator, CSV) is the source mode, so a CSV of vest data takes the vest path end to end.
- Only the channels the device gave are stored. Derived leads are computed on demand: III = II − I, aVR = −(I + II)/2, aVL = I − II/2, aVF = II − I/2.
- Everything is `Codable`, so persistence (SwiftData) can be added later without reshaping the model.
- `Baseline` stores `recording: ECGRecording?` instead of `waveform: Waveform?`; its heart rate comes from the recording. Demo baselines with no recording keep a plain heart rate.
- `RecordingEntry` stores `recording: ECGRecording?` instead of `waveform`, plus `analyzerVersion: String`.
- `WatchRecording` and `WatchClassification` are replaced by `ECGRecording` and `DeviceInterpretation`.

## 3. Sources

```swift
/// Any device or file an ECG comes from.
protocol ECGSource {
    var device: RecordingDevice { get }
    /// Permissions, pairing, connecting. Throws `ECGSourceError`, which the screen can explain.
    func prepare() async throws
    /// Waits for the first recording that starts after `date`. Nil if none arrives within `timeout`.
    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording?
}

/// Optional: the device reports its state live.
protocol ECGStatusReporting: ECGSource {
    var reportsHeartbeat: Bool { get }
    func statusUpdates() -> AsyncStream<DeviceStatus>
}

/// Optional: the app starts the recording.
protocol ECGRecordingControl: ECGSource {
    func startRecording(duration: Duration) async throws
}

struct DeviceStatus: Sendable {
    var isConnected: Bool
    var electrodeContact: [Electrode: Bool]?
    var heartbeatDetected: Bool?
    var isRecording: Bool
    var movementDetected: Bool
}

enum ECGSourceError: Error {
    case healthUnavailable, accessDenied, deviceNotFound, unreadableFile(String)
}
```

### Capabilities decide the screens

| The source… | The parent sees |
|---|---|
| reports status | the live check before recording (electrodes, and heartbeat when reported); "signal lost" and "child moving" during recording |
| lets the app start a recording | the in-app countdown |
| does neither | "Record on the device" → "Waiting for the recording" → the check runs on the recording |

This fits the real vest whatever RCBE's answer turns out to be.

### Adapters

| Adapter | Device | Status | Start | Notes |
|---|---|---|---|---|
| `HealthKitECGSource` | Apple Watch | – | – | Today's HealthKit code, returning `ECGRecording` with lead I and Apple's classification. |
| `SimulatedWatchSource` | Apple Watch | – | – | As today, driven by the facilitator's scenario. |
| `SimulatedVestSource` | vest | ✓ | ✓ | New. Synthesises electrode potentials RA, LA, LL, V1 and builds leads I, II, V1. The scenario shapes the signal itself: a loose electrode makes its leads flat or noisy, abnormal is fast and irregular, unsure is 17% above baseline. Status follows the scenario: not found, no heartbeat, loose electrode, contact lost or movement during recording. |
| `FileECGSource` | either | – | – | Reads a CSV and returns it at once, ignoring the `after` date; its start date is the moment it's read. Shows the "no status" path. |

### Source modes

Chosen per device in the facilitator panel. `store.makeSource(for:)` replaces `makeWatchSource()`.

- Vest: Simulated · From file. "Real" appears once a vest adapter exists.
- Apple Watch: Health · Simulated · From file. The Simulator defaults to Simulated, a phone to Health.

### CSV format

```
# sampleRate=500      required unless there is a time column
# units=mV            mV (default) or uV
# device=vest         optional
I,II,V1               lead names, or electrode names RA,LA,LL,V1 (leads are then computed)
0.012,0.034,-0.010
…
```

Also accepted:
- a `time` column (seconds), from which the sample rate is derived;
- CSV exported from PhysioNet: `'Elapsed time','MLII','V5'` with a units row below. `MLII` maps to II, `MLIII` to III.

Unknown columns are ignored. A file with no known lead, no sample rate, or rows of different lengths is rejected with a readable reason.

## 4. Signal check and analysis

### Signal check

`RecordingQualityCheck` looks at the recording, not the device, and keeps the three steps parents already see.

| Step | Passes when |
|---|---|
| Received | The source returned a recording. A failure explains the source error. |
| Looks like an ECG | At least one channel passes the beat detector: 10+ beats, shape consistency ≥ 0.5, heart rate 40–250 bpm. |
| Electrodes on the skin / clear enough | Every expected channel is usable: not flat, not clipped, not noisy, long enough. For Apple Watch, Apple's classification is not "poor reading". |

Which electrode is loose, from the bad leads:

| Bad leads | Electrode |
|---|---|
| I and II | RA |
| I and III | LA |
| II and III | LL |
| V1 only, limb leads fine | V1 |
| I, II and III | RL (ground), the vest not on, or more than one loose: all limb electrodes are named |
| every lead | nothing usable; this fails "looks like an ECG" |

Limb leads are judged first, because V1 is measured against the average of RA, LA and LL and suffers whenever one of them is loose. III is derived from I and II when the device doesn't record it. Contact reported by the device is merged in. The result is a `QualityReport`: the failed step, loose electrodes, quality per channel, and the beats from the best channel.

### Analysis

```swift
protocol RecordingAnalyzer {
    /// Saved with each recording, so we know which analysis produced a result.
    var version: String { get }
    func analyze(_ recording: ECGRecording, quality: QualityReport, baseline: Baseline) async -> AnalysisResult
}
```

`RuleBasedAnalyzer` generalises today's `WatchAnalyzer`. The worst status from all rules wins:

1. **Device interpretation**, when present: atrial fibrillation → abnormal; inconclusive → unsure. Unchanged.
2. **Heart rate vs baseline:** a change of 20%+ → abnormal; 15–20% → unsure. Unchanged.
3. **New: rhythm vs baseline.** Beat-to-beat variability clearly above the baseline's → unsure; far above → abnormal.
4. **New: beat shape vs baseline.** The average beat is correlated with the baseline's average beat in the same lead. Low correlation → unsure; very low → abnormal.

- Rules 3 and 4 compare only leads both recordings have. A vest baseline and a watch recording meet on lead I.
- They are skipped when the baseline has no recording.
- All numbers live in one `AnalysisThresholds` struct, marked as placeholders for RSAB and the team. When in doubt, a rule returns unsure.
- The ML model will replace `RuleBasedAnalyzer` behind the same protocol, as Core ML or a server call.

`BeatDetector` additionally returns the R-peak positions and the average beat it already computes. Analysis runs off the main actor so a 5-minute vest recording doesn't block the UI.

## 5. Screens and the facilitator panel

The recording flow is built from the source's capabilities, not from the device:

```
Get ready (vest or watch guide)
  → [live check]        if the source reports status       (today's VestCheckView)
  → [countdown]         if the source can start a recording (today's RecordView)
     or "Record on the device"
  → fetch and check the recording → analysis               (today's WatchCheckView, made generic)
  → result
```

- Every path ends on the same "fetch and check" screen. After the countdown, the vest transfers its file and the check runs as it does for the watch and CSV.
- The simulated vest always delivers at least 30 seconds of signal, so the demo's short countdown still gives enough beats; the demo history and the new recordings are 30-second strips.
- A loose electrode found in the file shows the vest diagram with that electrode highlighted, and "Record again".
- The clinic baseline uses the same sources and check. The simulated vest now gives a real baseline recording, so rules 3 and 4 work in the demo.
- Parent screens don't change.
- The doctor's recording detail shows every lead, the device model, the device's own interpretation and the analyzer version.
- The demo history (three past recordings) is generated the same way: a synthetic recording through the analyzer. The doctor sees real traces; `DemoData.vestResult` is removed.

Facilitator panel:

- A "Data sources" section: vest Simulated / From file…; Apple Watch Health / Simulated / From file…
- A loaded file shows its name, length and leads.
- Two or three bundled CSV samples (normal, loose electrode, irregular rhythm) can be picked without the Files app.
- Scenarios still drive the simulators.

## 6. Verification

- **Unit tests (Swift Testing):**
  - derived leads (III = II − I, aVR, aVL, aVF);
  - CSV parsing: header comments, uV, a time column, electrode columns, PhysioNet format, each rejection;
  - signal check: each loose-electrode case, noise, too short, Apple's poor reading, device-reported contact;
  - each analysis rule; cross-device comparison on a shared lead; rules 3–4 skipped without a baseline recording;
  - every scenario end to end: simulator → check → analysis → expected status;
  - flow steps chosen from source capabilities.
- **UI tests:**
  - The 13 existing UI tests pass. The only identifier change is `watch.continue` → `check.continue`, because the check screen is shared by every device.
  - New: the vest from a bundled CSV (launch argument `-vestSource sample-loose`) takes the "no status" path and highlights the loose electrode.

## 7. Follow-ups found in review (2026-10-21)

The simulators hide these today; each needs RCBE's vest spec or the ML team's model before it can be done properly.

- **Real BLE vest adapter:**
  - Keep the call order the flow uses: `prepare()` (idempotent) → `statusUpdates()` → `startRecording()` → `nextRecording()`.
  - Add `stopRecording()`, called from Stop and from signal lost; today Stop only closes the flow.
  - Use the packet counter to count dropped packets, and let the check fail on heavy loss.
  - Tell the live check whether the vest reports electrode contact (like `reportsHeartbeat`); today the electrodes row needs all five contacts reported.
  - Ask the vest for at least 25 s, the check's minimum; only the simulator's 30 s padding hides the 20 s demo countdown today.
  - Keep one long-lived adapter, as with HealthKit; `GetReadyView` builds a source on every render through `capabilities(for:)`.
  - Honour `after` and `timeout` in `nextRecording`, and keep every channel of a recording at one sample rate (`Waveform.combined` assumes it).
  - Decide whether `statusUpdates()` serves one subscriber or several, and keep watching status after the live check turns green.
- **CoreML analyzer:** do the work off the caller's actor (documented on `RecordingAnalyzer`). Consider a throwing `analyze` or an "unavailable" outcome, so a model failure isn't shown to parents as a clinical "unsure".
- **Facilitator:** the "From Files…" import has only been tried with the bundled samples; check it, and cancelling it, on a device.
