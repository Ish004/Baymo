# Vest Simulator: two iPhones

## Bluetooth (default)

Run the Bluetooth simulator on the second iPhone. In Baymo, continue from **Connect your vest** during onboarding or open connection settings from ECG preparation. Allow Bluetooth. Baymo shows the first discovered vest in **Vest Found**, including its advertised name. Confirm **Connect**, or reject **Not My Vest** to keep searching for another device. **Not Now** skips optional connection during onboarding. Recording stays blocked until a device is connected and its sensors are ready.

There is no built-in Demo vest or device chooser before recording. Older on-phone preferences now resolve to Bluetooth. The local profile code `123456` is unchanged.

## Wi-Fi alternative

1. Open `ECG.xcodeproj`. Run the **VestSimulator** scheme on the second iPhone and tap **Start simulator**.
2. Run **ECG** (Baymo) on the patient phone. Both apps currently require iOS 27. Keep both phones on the same Wi-Fi and both apps in the foreground.
3. In Baymo, open **Profile → Recording source → Wi-Fi simulator → Connect Vest Simulator**. Enter the six-digit code displayed on the simulator and select its name. If Bonjour discovery is blocked, use the simulator's displayed Wi-Fi IP address and port.
4. Start an ECG in Baymo. Preparation uses the second phone's sensor states; Start waits for its acknowledgement. The simulator generates and streams the ECG. Baymo validates the entire stream, saves it locally, and shows **Saved · not analysed / Test recording** in History.
5. Reopen either app after a network disconnect, then pair again and start a fresh recording. Incomplete attempts are discarded; there is no silent resume or substitution with an on-phone generator.

Both targets declare the Bonjour service and Local Network permission. Allow this permission on both phones. Guest Wi-Fi may isolate devices; an IP address cannot bypass that isolation. See [Apple's local-network privacy guidance](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

The scheme uses the existing signing team; choose an available team/device in Xcode if needed. The separate doctor application is unchanged.

## Controls and behaviour

- Heart rate 30–220 bpm, amplitude, noise and irregular timing; Rest/Fast/Irregular/Noise presets.
- Five electrode contacts, movement, heartbeat presence, battery and simulated vest power.
- Changes affect subsequent packets; the waveform preview shows lead II from the latest packet. Heart rate, noise, strip, demo case, and sensor toggles stay editable during a recording.
- A loose electrode, movement, heartbeat loss, or power loss stays in the same attempt. Later samples follow the new sensors: a loose arm zeros lead I, a loose leg zeros lead II, a loose chest electrode zeros V1, and power or heartbeat loss zeros the packet. Baymo does not start a new session for these sensor changes.
- The length can change during the attempt. The simulator sends `revised` before any packet past the old length, and before an early `finished`. The saved recording keeps one session ID. The new length cannot drop samples already sent.
- **Vest disconnects** and **Drop connection** close the socket. That ends the attempt. Baymo reports a technical failure, never a clinical result. A silent peer times out after eight seconds without messages.
- Movement adds an artifact and telemetry warning without stopping acquisition. Heartbeat-off before starting blocks preparation; during acquisition it creates a flat signal which is saved as unanalysed test data.
- Backgrounding the simulator stops its listener/recording. Backgrounding Baymo during a session interrupts the connection. Both apps disable auto-lock during an active simulator session; switching to another app still interrupts acquisition.
- Simulator controls persist locally on the simulator phone. Baymo persists the source preference, raw signal and acquisition context. Pairing is deliberately not restored automatically.

The simulator only creates engineering test fixtures. It does not supply a real patient measurement, baseline or model output.

## Transport contract v1

Shared implementation: `VestLink/`. Baymo adapter: `ECG/Signal/ExternalVestSource.swift`. The simulator is a separate app target; no doctor-app code is used.

Bonjour service `_baymo-vest._tcp`, one paired client at a time, TCP through Network.framework. Each message is a four-byte **unsigned big-endian JSON byte length**, followed by UTF-8 JSON. Maximum JSON size: 128 KiB. The receiver handles partial and coalesced TCP reads. JSON `version` must be `1`; unknown protocol versions close the connection. Dates use milliseconds since Unix epoch (UTC). IDs are UUID strings. Optional fields are omitted.

This is a local development transport for **synthetic data only**. TCP and the pairing code are not encrypted; the code selects/authorizes the test session, not a production security boundary. Do not reuse this transport for real patient ECG without authenticated encryption and a device trust design. No child profile, notes or baseline are sent to the simulator.

| Direction | `kind` | Relevant fields / meaning |
|---|---|---|
| Baymo → simulator | `pair` | `commandID`, `code` (six digits shown on simulator) |
| simulator → Baymo | `paired` | matching `commandID`, `name`, `telemetry` |
| simulator → Baymo | `status` | `telemetry` every second and on changes |
| Baymo → simulator | `start` | `commandID`, new `sessionID`, `durationSeconds` (1–600) |
| simulator → Baymo | `started` | matching IDs, `metadata`; sent before any samples |
| simulator → Baymo | `revised` | `sessionID`, new `durationSeconds` (1–600) for the same attempt; sent before any packet past the previous length and before an early `finished` |
| simulator → Baymo | `samples` | `sessionID`, zero-based `sequence`, `offset` in samples **per lead**, interleaved `samples` |
| simulator → Baymo | `finished` | `sessionID`, next `sequence`, `totalSamples` **per lead**, `digest` |
| Baymo → simulator | `received` | `sessionID`; complete data received and validated, **not a disk-save acknowledgement** |
| Baymo → simulator | `cancel` | `commandID`, active `sessionID`; discard incomplete attempt |
| simulator → Baymo | `cancelled` | matching command/session IDs |
| simulator → Baymo | `error` | relevant command/session IDs, `detail`; technical failure only |

`metadata`: `startedAt`, `sampleRate: 250`, `leads: ["I", "II", "V1"]`, `unit: "mV"`, requested `durationSeconds`, `origin: "simulated"`, `generatorVersion: "synthetic-vest-1"`.

`telemetry`: `connected`, `contacts` with all five keys `ra/la/rl/ll/v1`, `heartbeat`, `moving`, integer `battery` (0–100), `recording`. This is sensor context, not an ECG classification. Signal generation settings do not get interpreted as model output.

Each sample packet carries at most one second (250 samples per lead, 750 Float32 values). Array order is `[I₀, II₀, V1₀, I₁, II₁, V1₁, …]`. Values must be finite and within the protocol's ±100 mV transport bound. That bound is a corruption guard, not a clinical quality threshold.

`digest` is lowercase hex SHA-256 of the **entire interleaved stream**, each Float32 bit pattern encoded as four little-endian bytes, independent of JSON formatting. For duration D, completion requires exactly `250 * D` values per lead, uninterrupted sequence/offset, matching session ID and digest. D is the latest `revised` length when the simulator changed it, otherwise the length from `started`. A UI countdown or the last sample packet alone can never complete a recording. A missing FINISHED times out at the source; no partial result is saved.

Start/cancel responses are cached for the last 32 command IDs per connection. Identical retries replay the acknowledgement; reusing an ID with changed content is rejected. A new start replaces the previous attempt. Old session packets are ignored by Baymo. Reconnection always creates a new session; retransmission/resume across connections is not implemented. The UI currently uses fresh commands rather than automatic retries.

## Storage and future model boundary

Patient baseline versions and a persistent analysis lifecycle are now available; see [baseline and analysis](ecg-analysis.md). The Core ML engine itself remains a later stage.

`ECGRecording.id` is the session ID. Baymo uses local receipt of STARTED for the recording's History time, so a different clock on the simulator cannot move it to another day. `ECGAcquisition` separately preserves remote start time, local receive time, protocol/generator version, units and timestamped sensor telemetry. Raw channels plus this optional metadata survive binary storage and full JSON archive export. Older recordings decode without the new metadata. CSV export remains a signal exchange format and does not preserve all acquisition context.

```mermaid
sequenceDiagram
    participant S as VestSimulator (iPhone 2)
    participant A as Baymo source adapter
    participant D as Local storage
    participant M as Future Core ML analyzer
    A->>S: pair(code), start(commandID, sessionID, duration)
    S-->>A: started(metadata)
    loop Acquisition
        S-->>A: status + ordered sample packets
    end
    S-->>A: finished(count, SHA-256)
    A->>A: Validate session, format, order, count and hash
    A-->>S: received(sessionID)
    A->>D: Raw ECG + acquisition context + notAnalyzed
    Note over D,M: Model integration is a later stage
    D-->>M: Current raw ECG + selected patient baseline
    M-->>D: Versioned analysis or retryable technical failure
```

Before implementing Core ML, the ML team must supply an executable `.mlpackage`/`.mlmodel`, model version, exact input/output names, tensor types/shapes, required lead order/rate/window, preprocessing and missing-data rules, baseline eligibility/versioning, calibrated score semantics and golden input/output fixtures. The simulator's 250 Hz/three leads describe acquisition and do **not** predetermine the model input. Resampling/windowing must be explicit, versioned and independently tested.

Keep model execution state separate from clinical interpretation. Missing baseline/model, incompatible input and inference errors leave the raw recording saved and retryable. A baseline-relative change is not a diagnosis, and a raw score does not directly trigger emergency advice. Synthetic origin must stay visible through any future analysis.

## Verification

- `VestProtocolTests`: fragmented/coalesced frames, version/size bounds, signal format, stale sessions, ordering, duplicates, nonfinite samples, exact count and hash.
- `VestNetworkTests`: real loopback TCP between separate source/server objects; pairing rejection/recovery, complete recording, persistent signal encoding, cancellation, new sessions, electrode loss, packet loss, corrupted hash, absent FINISHED and connection loss. Runs with the regular ECG logic tests.
- `ExternalSimulatorUITests`: opt-in UI integration with **the standalone simulator app running on another virtual iPhone**. Start its Debug build with `-simulatorAutoStart -pairingCode 123456 -listenPort 31415`, then run the test with `TEST_RUNNER_ECG_EXTERNAL_SIMULATOR_UI=1`. It pairs through Bonjour/code, records and verifies the saved result in History.
- Physical iPhone Wi-Fi, permission prompts, network isolation, background/lock and recovery still require testing on the actual two phones before distribution. Simulator results do not substitute for that check.

### Repeatable physical Bluetooth flow

`PhysicalVestFlowUITests` uses the real Bluetooth source and a separate persistent
`ECG-UITests.store`. It records for 30 seconds, opens the result, checks History,
relaunches Baymo and opens the stored waveform. It does not reset the normal app's
profile or recordings. The physical tests are skipped unless
`TEST_RUNNER_ECG_PHYSICAL_BLE_UI=1` is set.

1. Build/install both Debug apps with your signing team. Keep both iPhones unlocked
   and nearby. On the peripheral phone, open Vest Simulator, select Bluetooth and
   allow access. `testPrepareSimulatorPhone` can automate this permission step.
2. Keep Vest Simulator running independently of XCTest: XCTest terminates apps it
   launches when its test ends. After preparation, launch the installed app with:

   ```sh
   xcrun devicectl device process launch \
     --device "$VEST_PHONE_ID" --console \
     com.danilmasnaviev.VestSimulator -- -simulatorBluetoothAutoStart
   ```

   The auto-start flag exists only in Debug. Substitute your bundle prefix if changed.
3. In another terminal, run the patient-phone flow:

   ```sh
   TEST_RUNNER_ECG_PHYSICAL_BLE_UI=1 xcodebuild test \
     -project ECG.xcodeproj -scheme ECG \
     -destination "platform=iOS,id=$PATIENT_PHONE_ID" \
     -derivedDataPath /tmp/baymo-physical-flow \
     -allowProvisioningUpdates \
     -only-testing:ECGUITests/PhysicalVestFlowUITests/testConnectRecordResultAndHistoryAfterRelaunch
   ```

Set `VEST_PHONE_ID` and `PATIENT_PHONE_ID` to the identifiers listed by
`xcrun devicectl list devices`. Screenshots are attached to the test result.
The `-testExternalFlow` Debug fixture also writes `Library/Application Support/VestFlow-UITests.log`
with connection timing, sample counts and navigation events; it contains no waveform
or patient profile. A normal launch does not write this trace.

`testClosingConnectionSheetPreservesResultNavigation` runs without physical phones
and covers closing connection settings before recording and navigating to the result.
It uses a generated signal, so it complements rather than replaces the Bluetooth test.
`testSimulatorResumesBluetoothAfterBackground` runs on the peripheral phone and checks
that advertising returns after switching away and reopening Vest Simulator.

See the [20 November physical-flow verification](verification/2026-11-20-physical-vest-flow.md)
for confirmed outcomes and remaining limits.


## Scripted demo results

Enter onboarding doctor code **123456** to create the local Ish profile with a generated,
versioned demo baseline. For an existing local profile, use **Today → Profile → Recording
source → Simulator demo → Enable demo baseline & results**. This preserves history and any
active patient reference; the separate demo reference is pinned to each scripted result.
Clinic-linked profiles ignore simulator result overrides.

In **Vest Simulator**, choose **Demo result** before starting a recording in Baymo. Both
Bluetooth and Wi-Fi support:

- **All looks good**: scripted no-change result.
- **Change detected**: scripted changed result and its follow-up screen.
- **Unable to determine**: scripted inconclusive result with retry.
- **Automatic (no override)**: normal capture/analysis pipeline; no scripted conclusion.

The ECG strip and Fault controls remain independent. A changed strip does not automatically
select a changed result. A transport failure still interrupts recording; choosing a positive
result cannot bypass a failed capture. Selection is frozen at capture start. Result, baseline
version, original ECG and the `demo-fixture/1` analysis attempt persist in History. Result
screens explicitly label scripted outcomes **Demo · no ML analysis**.

Wire compatibility: BLE status retains its 16-byte CRC-protected layout. Status flags bits
4–6 encode the demo outcome (0 = no override, 1 = usual, 2 = changed, 3 = unclear); low fault
bits remain unchanged. Older status packets default to no override. Wi-Fi adds optional
`VestMetadata.demoOutcome` with the same raw values, pinned in the start acknowledgement.
No outcome is inferred from patient names, selected filenames or waveform heuristics.

Validation on 20 November 2026: 52 unit/integration tests passed, including all four BLE
outcomes through packet decoding → flow result → disk reload and all four Wi-Fi outcomes
over loopback TCP. UI tests passed for onboarding with code 123456, baseline versions and
reprocessing after relaunch, and changed/inconclusive result screens. Both iPhone targets
built successfully. The new scripted override has not yet been exercised over radio between
two physical iPhones; the earlier physical capture test covered the unoverridden path.
Local evidence: `/tmp/ecg-demo-outcomes-v2.xcresult`, `/tmp/ecg-demo-baseline-ui-v2.xcresult`,
and the passing `DesignStatesUITests/testDemoResultChoicesAndRecordingComplete` within
`/tmp/ecg-demo-ui.xcresult` (that bundle also contains an earlier stale onboarding-test failure,
corrected and passed in the baseline UI rerun).

## One-phone demo (doctor code 112233)

For a demo with only one iPhone, enter doctor code **112233** in onboarding. It creates the
same made-up Rakha Wijaya profile and demo baseline as 123456, but the vest is simulated on
this phone until RCBE delivers the real one:

- Connect your vest acts out the real screens (Searching, Vest Found, Vest connected) with no
  Bluetooth permission or second phone.
- Every check uses `SimulatedVestSource`. Nothing on screen says it is a demo.
- Pick the next result in the hidden facilitator panel (long-press the line at the bottom of
  Profile): **One-phone demo result** (All looks good, Changes detected, Unable to determine).
  Problems during a check (child moving, signal lost, vest disconnected) are under **Next attempt**.
- A lost signal or disconnected vest stays on screen until the parent taps Record Again.
- **Recording length** in the same panel sets how long the demo check runs.

Code 123456 is unchanged: it uses Vest Simulator on a second phone, and its result is picked
in Vest Simulator. A clinic link turns both demos off.
