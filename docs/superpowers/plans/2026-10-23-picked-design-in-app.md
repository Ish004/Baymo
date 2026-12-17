# The Picked Design in the App — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Home, a single vest session screen with pauses, and a result screen that shows what was seen on the child's ECG, as in the "I · Picked" mockups and the user's result reference.

**Architecture:**
- **Pure, unit-tested models:** `RecordingFindings`, `UrgencyLevel`, `DaySlots` and `SessionModel`. The simulator gains the pause timelines and two scenarios.
- **SwiftUI screens on top:** `HomeView` (rewritten), `SessionView` (new; replaces the live check, record and signal-lost screens for sources that report status and control recording) and `ResultView` (rewritten around findings and Swift Charts).
- **Liquid Glass** through the system `.glass` / `.glassProminent` button styles.

**Tech Stack:** Swift 5 mode, SwiftUI, Swift Charts, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-10-23-picked-design-in-app-design.md`

## Global Constraints

- **Toolchain:** Xcode 27.1, iOS 27, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, approachable concurrency.
  - Pure types are `nonisolated`.
  - Heavy work is `@concurrent` or `Task.detached`, never a plain `nonisolated async` (that runs on the caller's actor).
- **Project file:** don't edit `project.pbxproj`; new files are picked up automatically.
- **Commits:** author danilmvv, with NO `Co-Authored-By` or other trailers.
- **UI tests are paused** (the suite is skipped):
  - don't add, update or run UI tests;
  - verify screens by hand on the Simulator iPhone 18 Pro Max `2F3584BC-E047-476B-94CF-BEDA272C218E` (the user's demo device): build with `-derivedDataPath build/DemoDD`, install and launch with `-skipSetup`, and take screenshots with `xcrun simctl io <id> screenshot`;
  - keep the accessibility identifiers the spec lists.
- **Unit tests only:**
  ```bash
  SIM=61136236-B8AE-4F1D-A23B-26CFF94A05B8
  xcrun simctl bootstatus $SIM -b > /dev/null
  xcodebuild test -project ECG.xcodeproj -scheme ECG -destination "platform=iOS Simulator,id=$SIM" \
    -derivedDataPath build/DerivedData -parallel-testing-enabled NO \
    -only-testing:ECGTests 2>&1 | grep -E "error:|passed|failed|TEST (SUCCEEDED|FAILED)" | tail -40
  ```
  Run only one of your own xcodebuild processes at a time, and leave the `AgentDeviceRunnerUITests` processes alone.
- **Apple Watch:** keep all of its code. Every switch over `RecordingDevice` and `DemoScenario` is exhaustive, with no `default:`.
- **Parent-facing medical sentences are drafts:** mark them with `CareText(isApproved: false)` or the existing draft badge. Model reasons stay doctor-only.

---

### Task 1: Findings, urgency, day slots, session model and simulator pauses (pure logic)

**Files:**
- Create: `ECG/Signal/RecordingFindings.swift`, `ECG/Model/DaySlots.swift`, `ECG/Features/Recording/SessionModel.swift`
- Modify: `ECG/Signal/RecordingAnalyzer.swift` (thresholds + segment rule), `ECG/Model/Models.swift` (`DemoScenario` cases, `UrgencyLevel`), `ECG/Content/CareContent.swift` (urgency titles, summary sentences as drafts), `ECG/Signal/SimulatedVestSource.swift`, `ECG/Signal/SyntheticECGSignal.swift` (piecewise heart rate)
- Test: `ECGTests/RecordingFindingsTests.swift`, `ECGTests/DaySlotsTests.swift`, `ECGTests/SessionModelTests.swift`; update `ECGTests/ECGSourceTests.swift` for the new timelines

**Interfaces (produces):**
- `AnalysisThresholds` gains `segmentMinimumSeconds = 5`, `segmentMergeGap = 2`, `segmentUnsureSeconds = 5`, `segmentAlertSeconds = 10` and `closeUpSeconds = 6`, all placeholders.
- `nonisolated struct RecordingFindings: Sendable`:
  - `struct Segment { start: Double; end: Double; direction: Direction (.faster/.slower) }`;
  - `heartRateSeries: [(time: Double, bpm: Double)]`, `usualRange: ClosedRange<Double>?`, `segments: [Segment]`, `duration: Double`;
  - `closeUp: CloseUp?`, where `CloseUp` is `{ lead: ECGLead; start: Double; sampleRate: Double; samples: [Float]; rPeakTimes: [Double] }`;
  - `usualBeat: [Double]?`, `usualBeatSampleRate: Double?`;
  - `static func make(recording: ECGRecording, quality: QualityReport, baseline: Baseline, thresholds: AnalysisThresholds = .placeholder) -> RecordingFindings`;
  - `func summary(childName: String, status: RecordingStatus) -> String`, with the spec's §5 sentences. Times are formatted m:ss.
- **Analyzer.** `RuleBasedAnalyzer` adds the segment rule from spec §5, built on `RecordingFindings.make`.
- `enum UrgencyLevel: Int, CaseIterable { case asUsual = 1, nextVisit, today, now }`:
  - `static func level(for status: RecordingStatus) -> UrgencyLevel`: `noChange` → `.asUsual`; `unsure` and `abnormal` → `.today`;
  - `title: CareText`, using the spec §6 titles as drafts.
- **`DemoScenario`** gains `vestDisconnectedDuringRecording` ("Vest disconnected") and `changeInPart` ("Change in part of the recording").
- **`SimulatedVestSource.recordingTimeline`:**
  - returns `[(fraction: Double, after: Double, status: DeviceStatus)]`, where `after` is extra wall-clock seconds after the fraction point;
  - the signal-lost, movement and disconnected events follow spec §4: contact back after 4 s, movement over after 3 s, connection back after 5 s, and `isRecording` stays true throughout;
  - `changeInPart` builds the synthetic recording with the faster stretch from 25% to 75% at 1.5× the resting rate (slightly irregular).
- **`DaySlots`:**
  - `nonisolated enum SlotState: Equatable { case done(changed: Bool, entryID: RecordingEntry.ID), missed, upcoming, next }`;
  - `nonisolated struct DaySlot { time: Date; state: SlotState; partOfDay: PartOfDay (.morning/.afternoon/.evening) }`;
  - `nonisolated enum DaySlots { static func slots(on day: Date, schedule: [ScheduledTime], recordings: [RecordingEntry], now: Date, calendar: Calendar = .current) -> [DaySlot] }`:
    - each recording goes to the closest slot of its day;
    - a slot more than 2 hours in the past with no recording is `.missed`;
    - the first not-yet-done slot that is not missed is `.next` on today;
    - later ones are `.upcoming`;
  - `static func week(containing now: Date, …) -> [(day: Date, slots: [DaySlot])]`, Monday to Sunday.
- **`SessionModel`** (pure, `nonisolated struct`, driven by the view):
  - `enum Stage { case checking, ready, recording, paused(PauseReason), checkingResult, failed }`;
  - `enum PauseReason: Equatable { case sensors([Electrode]), movement(calmSecondsLeft: Int?), connection }`;
  - `var elapsed: Int`, `let total: Int`, `var pausedFor: Int`;
  - `mutating func receive(_ status: DeviceStatus)` decides paused or healthy while recording;
  - `mutating func tick()`, once per second:
    - recording and healthy → `elapsed += 1`; at `total` → `.checkingResult`;
    - paused → `pausedFor += 1`;
    - movement over → the calm countdown 5 → 0, then resume;
  - `var offersGiveUp: Bool { pausedFor >= 120 }`;
  - `mutating func start()` (ready → recording) and `mutating func restart()` (back to `.checking`, elapsed 0).
  - The check stage keeps using the existing `LiveCheck` states; `SessionModel` only needs `.checking` → `.ready` when the view says the live check passed (`mutating func checkPassed()`).

- [ ] **Step 1: Write the failing tests**
  - **`RecordingFindingsTests`:**
    - a 30 s `syntheticVest(heartRate: 104)` against a baseline of 104 → no segments, a band of 88.4…119.6, and the "stayed in Ish's usual range" sentence;
    - a `changeInPart` simulated recording (60 s) → one `.faster` segment covering roughly 15–45 s (±3 s);
    - two out-of-range stretches 1 s apart merge;
    - a 3 s stretch is ignored;
    - a whole-recording 150 bpm → the "Throughout the recording" sentence;
    - a baseline with heart rate 0 → `usualRange == nil` and the "compared with" sentence;
    - the close-up starts at the first segment start + 1 s and lasts 6 s;
    - `usualBeat` is non-nil when the baseline has a recording.
  - **Analyzer:**
    - `changeInPart` → `.abnormal`;
    - the existing `SimulatedVestScenarioTests` expectations still hold.
  - **`UrgencyLevel.level`:** the mapping.
  - **`DaySlotsTests`:**
    - 08:00 done at 08:05 → `.done(changed: false)`;
    - 18:00 with an abnormal entry at 18:03 → `.done(changed: true)`;
    - 08:00 with no entry at 10:30 → `.missed`;
    - at 10:30, 18:00 → `.next`;
    - a week starts on Monday.
  - **`SessionModelTests`:**
    - healthy ticks count up and reach `.checkingResult` at total;
    - a status with an electrode off → `.paused(.sensors([.la]))` and ticks don't count;
    - contact back → recording resumes;
    - movement → paused; movement over → a calm countdown 5…1, then recording;
    - disconnected → `.paused(.connection)`;
    - 120 paused ticks → `offersGiveUp`;
    - `restart()` → `.checking`, elapsed 0.
  - **Simulator timelines:** the signal-lost and disconnected events have `after` 4 and 5 and keep `isRecording` true.
- [ ] **Step 2: Run `-only-testing:ECGTests`.** Expected: compile failure.
- [ ] **Step 3: Implement.** Every new scenario case goes into every switch over `DemoScenario`.
- [ ] **Step 4: Run all unit tests.** Expected: all pass.
- [ ] **Step 5: Commit:** "Add findings, urgency levels, day slots, a session model and pausing simulator scenarios".

### Task 2: Home and the session screen

**Files:**
- Create:
  - `ECG/Shared/Glass.swift`: small helpers, for example `.primaryGlassButton()` → `.buttonStyle(.glassProminent).tint(.accentColor)`, `.secondaryGlassButton()`, and `GlassCircleButton`;
  - `ECG/Features/Recording/SessionView.swift`.
- Modify:
  - `ECG/Features/Home/HomeView.swift`: rewrite to spec §3;
  - `ECG/Features/Recording/RecordingFlow.swift`: add `Step.session`;
  - `ECG/Features/Recording/GetReadyView.swift`: entry points only;
  - `ECG/Model/DemoStore.swift`: whatever Home needs, for example `todaySlots` and `weekSlots` via `DaySlots`.
- Delete only if nothing uses them any more: `LiveCheckView`, `RecordView`, `SignalLostView`. The `LiveCheck` logic moves or stays wherever `SessionView` can use it.

**Interfaces:**
- **Consumes:** `SessionModel`, `DaySlots`, `UrgencyLevel` and the scenarios (Task 1); the existing `LiveCheck`, `SignalLayer.problem`, `RecordingQualityCheck`, analyzer and `PendingResult`.
- **Routing.** `RecordingFlow.step(after:capabilities:)`: a source that reports status AND controls recording goes to `.session`. Other capability combinations keep their current steps.
- **Home Start:**
  - when `store.chosenDevice` makes such a source and `!store.needsGuide(for:)`, Start opens the flow straight at `.session`, skipping Get ready;
  - otherwise it opens Get ready as today;
  - "Use another device" opens Get ready.
- **`SessionView`** follows spec §4 exactly: toolbar, timer card, blocks, states and the checking-result stage. It reuses `RecordingCheckView`'s fetch → check → analyze → `flow.finish` logic. Factor it into a shared helper rather than copying it.
- **Identifiers:** `home.start`, `home.weekStrip`, `home.today`, `home.emergency`, `signal.start`, `signal.checkAgain`.

- [ ] **Step 1: Build `Glass.swift` and the Home rewrite.** Check them by hand on the demo Simulator (screenshot).
- [ ] **Step 2: Build `SessionView` and the routing.** Check by hand with these scenarios:
  - normal (check → start → count → result);
  - loose electrode during the check;
  - signal lost, movement and vest disconnected during recording (pause, the highlighted block, carry on);
  - Stop;
  - "Still not connecting" after a long pause. Shorten it only for the check with a debug constant if needed, then restore it.
- [ ] **Step 3: Run all unit tests.** Expected: all pass.
- [ ] **Step 4: Commit** in two parts: "Rebuild Home around the week, the next check and today" and "Check, record and pause on one session screen".

### Task 3: The result screen

**Files:**
- Modify: `ECG/Features/Recording/ResultView.swift`. Split it into `ResultView.swift` plus `ECG/Features/Recording/WhatWeSawCard.swift` (charts) if it helps.
- Modify: `ECG/Content/CareContent.swift` (the not-a-diagnosis note and the "what to do now" sheet content as drafts).

**Interfaces:**
- **Consumes:**
  - `RecordingFindings.make` and `summary` (Task 1);
  - `UrgencyLevel`;
  - `store.recording(for:)` and `store.baseline`;
  - the existing pills, info sheet and noted-signs and emergency-sign behaviour from commit 8ccce0f.
- **Behaviour:** spec §6.
  - Findings are computed once per screen, off the main actor, from the saved recording and the current baseline.
  - The charts use Swift Charts for the heart rate (`result.heartRateChart`). The close-up is a `Canvas` or `Path` on the ECG-paper grid (`result.closeUp`).
  - When the recording is missing (for example an entry saved without a signal), show the urgency card and the text without the charts.

- [ ] **Step 1: Rewrite the screen.**
- [ ] **Step 2: Check by hand on the demo Simulator:**
  - normal → level 1, the stayed sentence, the band with no shading, the close-up with the usual beat;
  - `changeInPart` → level 3, a shaded segment, "Call clinic" and "What to do now";
  - abnormal → "Throughout";
  - the pills still toggle without the screen jumping.
- [ ] **Step 3: Run all unit tests.** Expected: all pass.
- [ ] **Step 4: Commit:** "Show what was seen on the result: urgency, heart rate against the usual range, a heartbeat close-up".
