# Physical vest flow — 20 November 2026

## Confirmed on two physical iPhones

Baymo ran on iPhone 17 and Vest Simulator on iPhone 16, both using iOS 27.2.
The patient test used real CoreBluetooth and a separate `ECG-UITests.store`.
No normal profile or recordings were reset.

Two complete runs passed. The second run used the final Baymo navigation change without
render-time diagnostic reads or a diagnostic navigation-path observer. The separate
Vest Simulator foreground-recovery adjustment below was made afterwards.

1. Discover the peripheral and confirm it in Vest Found.
2. Connect and receive ready-electrode status.
3. Start a 30-second recording and receive the external signal over Bluetooth.
4. Finish capture/validation and reach Recording saved from the completion stage.
5. Open History and verify exactly one saved recording.
6. Terminate and relaunch Baymo with the same isolated persistent store.
7. Verify exactly one recording remains, open its details and Full recording.
8. Inspect the reopened waveform screenshot.

No baseline was selected in the test profile. The result correctly showed
Recording saved / Baseline needed rather than a scripted normal/abnormal finding.
The completion illustration can be too brief for XCTest's polling to capture once
the signal is already buffered; the trace and final result verify the transition.

Local result bundles:
- `/tmp/ecg-physical-resumed.xcresult` — full run passed in 80.7 seconds.
- `/tmp/ecg-physical-clean-navigation.xcresult` — final-code run passed in 95.5 seconds.

## Reproduced issue and navigation change

Before the fix, two physical runs received and validated the ECG and executed save,
then appended `.result`, but remained on Recording Complete. The result view never
appeared. The failure was after signal reception, not a missing Bluetooth stop packet.

The connection screen was closing itself through its environment dismiss action
inside a nested NavigationStack/sheet. SessionView now owns dismissal explicitly:
Continue and Not Now update its sheet binding. The subsequent result transition
and history/relaunch assertions passed on the physical phones. A stable ZStack
wrapper alone did not fix the failure and was removed. The exact internal SwiftUI
failure mechanism is not established by these tests.

A generated-source regression also covers entering the Bluetooth connection screen,
closing it and completing a recording. It complements the real-device test;
local-source success alone did not reproduce the original Bluetooth problem.

## Simulator lifecycle change

The Bluetooth simulator previously stopped advertising on background and did not
reactivate when returning to the foreground with Bluetooth still selected. It also
allowed auto-lock between recordings. The change reactivates the selected Bluetooth
link on foreground and keeps the screen awake while advertising.

The initial app-level foreground handler failed the device recovery test. Lifecycle
handling was then moved to SimulatorDashboard's scene-specific phase. That revised
Vest Simulator build succeeded and was installed, but its repeat recovery test was
blocked because both phones had auto-locked. This additional recovery change is
not yet physically verified; it is separate from the two successful recording flows.

## Limits and additional finding

- These runs verify the normal Bluetooth flow, not every fault scenario, longer
  recording duration, Wi-Fi configuration or model inference.
- A 30-second wall-clock session delivered about 27.4 seconds of waveform samples.
  The simulator stops at a wall-clock cutoff; scheduling and Bluetooth backpressure
  can reduce the number of samples sent before that cutoff. The exact contribution
  of each was not measured here. History reports the actual received sample duration;
  samples are not padded. This is a separate simulator timing issue,
  not the cause of the stuck result transition.
- No raw database was exported. Persistence was verified by relaunching the app and
  opening the saved waveform in its UI.
