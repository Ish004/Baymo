# Baymo: local app and external simulator

The patient app works without a vest, simulator phone, clinic connection or ML model. Open `ECG.xcodeproj`, select the **ECG** scheme and run on an iOS 27 simulator or device. A normal launch starts with an empty profile and keeps data between launches. The separate doctor app is not part of this change.

## Working flows

- Onboarding: welcome, what is recorded, privacy acknowledgement, local child profile and summary, analysis limitations, vest source selection and optional notification permission. Progress survives a relaunch; older unfinished step indices are retained. Clinic codes and automatic clinic linking are not implemented. Bluetooth access is requested only after choosing Bluetooth and starting a search. Demo vest needs no system permission.
- Today: ECG always remains the main card, with the next check or completed-day state. ECG, Symptoms and Journal shortcuts remain available while scrolling. No history on this screen.
- Journal: preset/custom activities, start time and optional end time, symptoms, notes and editing/deletion. Text notes and journal speech have their own editors, separate from symptom logging. Speech uses Apple's on-device transcriber, requires microphone permission and may require a model download. English is currently supported; typing is always available.
- ECG: choose a generated test signal (30 seconds, 1 minute or 5 minutes), connect Vest Simulator on a second iPhone, or import a CSV through Files. Preparation, countdown, cancellation, signal storage, symptoms/notes and CSV export work locally.
- History: week selection, separate calendar, All/ECG/Journal/Symptoms filters, details, editing/deletion and links between symptoms and their recording.
- Profile: name, birthdate, photo, height/weight, recording plan, reminders, source preference and care/emergency contacts.
- Privacy & data: export a JSON archive of the profile, settings, baseline, original ECG signals and diary; delete local app data and restart onboarding. The clinic PIN is not exported.

## Persistence and analysis boundary

`DemoStore` is the existing app state owner; the name is historical. Normal launches now use `ECGDatabase.onDisk()`. SwiftData schema V4 retains the V3 profile/activity fields and adds patient identity, baseline versions and independent analysis attempts through V2 → V3 → V4 migration. The existing `ECG-2.store` location is retained. An unavailable database shows a recovery screen; failed saves keep the current state in memory and expose a retry action.

New recordings use `CaptureOnlyAnalyzer` and the `notAnalyzed` status. No baseline is required, no prototype rhythm rule runs, and actual recordings do not receive a normal/abnormal conclusion or supposed change highlights. Existing historical outcomes are preserved when migrating. Generated ECGs are explicitly marked as test recordings. The original stored signals can be reprocessed later.

The built-in Demo vest in the Smooth scenario presents **All looks good**, explicitly labelled **Demo · no ML analysis**. A generated `Demo baseline` is saved once per patient without selecting it as the active patient reference. The scripted outcome is persisted as an independent attempt identified by `demo-fixture/1`; the recording keeps `notAnalyzed`. Imports, external sources and other scenarios do not receive this scripted success.

CSV files accept named lead columns (I, II, III, aVR, aVL, aVF, V1–V6), or the supported electrode columns. Include `# sampleRate=500` unless there is a time column. Units may be mV, uV or V. Optional `# start=<ISO8601>` preserves the original recording time. Exported `# origin=simulated` survives reimport. CSV uses the existing four-decimal export format; the full JSON archive retains the stored Float32 signals.

## External simulator and next stage

The separate **VestSimulator** iOS target now streams generated ECG and sensor events over the local network. Baymo discovers it, pairs by code and validates acknowledged recording sessions before saving. See [two-phone setup and protocol](vest-simulator.md) for controls, lifecycle, transport limits, data provenance and verification.

[Baseline versions and the independent analysis lifecycle](ecg-analysis.md) are now implemented. Saved ECGs can be requested again individually or in a batch; requests report missing baseline/model and preserve prior attempts.

**Core ML remains the next stage.** Agree the model package and versioned input/output contract first: lead order, sample rate, window length, preprocessing, baseline format, quality eligibility and score meaning. Add an analyzer using the preserved raw signal and baseline, with an independent analysis status and retryable technical errors. Keep clinical action policy separate from model scores. Model integration and validation are not implemented here.

## Verification

Run the ECG scheme's tests with Xcode's Test action. `OfflineAppTests` covers on-disk reopening, V2 migration, capture without baseline/analysis, linked symptoms, export and deletion. Existing signal/parser/source/persistence tests remain enabled. UI tests exercise fresh setup, activities, recording/import, relaunch, filters, calendar, export and deletion.

For local development:

- `-skipSetup` opens an isolated, in-memory demo. It never replaces the real database; demo controls are available only there.
- `-uiTesting` isolates test state and shortens recording to 3 seconds.
- `-uiTesting -persistentUITesting` uses a separate `ECG-UITests.store` to test relaunch. `-resetTestData` resets only that test database.
- `-pickSample sample-normal` replaces the system Files picker with a bundled fixture during UI testing.

Real-device checks still required before distribution: microphone/speech permissions and recognition, notification delivery, Photos access, Files/share sheet and physical-device background/lock behaviour. These are distinct from the automated simulator coverage.

## November 2026 design refresh

The patient screens follow the nine sections of the [Baymo Figma design](https://www.figma.com/design/WOlrrPfQ0iQVWfxDpidCqv/CH7---Final-Design?node-id=5434-143274). The source was inspected and exported through Safari on 16 November 2026.

- Onboarding: welcome, purpose, recorded data, privacy, local profile, connection, notifications and reminder times. Back navigation keeps its reserved space. Clinic-code linking remains unavailable; the profile is explicitly local.
- Today: the entire suggested-action card is tappable. Exactly two other actions scroll beneath it. ECG stays the main card between checks and after completion; journal gets an evening banner. The native tab bar and separate emergency action are retained.
- Vest preparation and recording: contact states, connection guidance, rising recording progress, movement and interruption states; downloaded illustrations use the current design.
- Results: saved/demo states stay separate from clinical analysis. The full saved signal can be browsed in successive four-second rows; the original data and CSV export are unchanged.
- Symptoms: selectable tiles, time and notes, saved confirmation, and the existing urgency routing. Clinical symptom categories have not been removed to match a mockup.
- Activity journal: compact white rows on pale aqua, native Edit/Delete swipe actions, activity details and separate typed notes. Say It Instead opens its own microphone and review screen, never the symptom form. A conservative local parser proposes known activities and explicit unambiguous numeric times. Unknown times, overnight ranges and future timestamps require correction; nothing is saved before confirmation. The full transcript is retained as a journal note. Natural-language/ambiguous times and recurring activity templates still need a separate implementation; they are not silently guessed.
- History: selected-day week strip, separate calendar sheet, filters and empty state. Status marks describe saved checks, not a claim of normal rhythm.
- Profile: child details, care contacts, schedule, reminder settings, vest help, privacy, export and deletion. Baseline and analysis tools remain accessible.

The optional `journalReminderMinutes` and `journalRemindersEnabled` preferences migrate without changing older archives. Completing reminder setup defaults to 21:30. Notification permission and the master reminder switch are still required for delivery. Journal notifications do not use ECG start actions.

New assets exported at 3× from the file's Illustration frame (`5434-153514`): `ChildProfileReady`, `ChildRecordingComplete`, `BluetoothSwitchGuide`, and the refreshed `VestDisconnected`. Decorative result marks use native components; the notification preview uses the refreshed Baymo artwork. The lower Animation frame supplied updated welcome, care team, vest, permission and Control Center illustrations. These are static 3× PNG exports: Figma Motion tracks are not an exported playable animation. Recording progress continues to animate natively.

Home was rechecked against the updated section `5434-144970` later on 16 November: taller ECG cards, the previous recording status, compact care-team follow-up, a white journal reminder, and the supplied `HomeChecksComplete` illustration (633×777 PNG at 3×, exported from `5488-14765`). A success status is only shown for a completed demo fixture and remains labelled Demo. Saved unanalysed recordings only say Recording saved.

### Journal, symptoms and history UX audit — 16 November 2026

Compared the patient screens with Figma sections 6, 7 and 8 (the same-day Safari exports; Journal also checked live in Safari).

- Removed the shared symptom/journal entry form. Symptoms keep their selection, time, notes and existing care routing. Journal recording has its own prompt, microphone, transcript, editable activity suggestions and save action. Typed journal notes remain available without microphone permission.
- Journal rows open details; Edit is explicit in details and in native swipe actions. Start/end time ranges and activity-specific icons are shown. The microphone starts capture directly, instead of opening an intermediate symptom-style form.
- History uses one compact chronological group, with time on the left and content on the right. Planned checks are no longer presented as saved records. Filters and the selected-day counts remain available.
- Calendar: teal weekday header, consistent whole/partial/changed/missed day marks, selected-day highlight, separate month navigation and return to the selected week. “Recorded” describes completion, not a medical conclusion.
- Detail sheets identify Activity, Symptoms or Journal, and show notes and symptoms without repeating a nested list card.
- Deliberate differences: retain the supported ninth symptom, optional ongoing/context controls and safety routing; no clinical rules are removed to match a static mockup. Repeat scheduling now creates reviewable drafts rather than completed entries; see the full audit below.

Voice hardware/permission and speech recognition still require an iPhone check. UI automation uses a journal-specific sample transcript; it verifies review, cancellation and persistence in app state rather than real acoustic recognition.


Full screen/state inventory, adaptations, new recurrence behaviour and validation: [Figma flow audit](figma-flow-audit.md).
