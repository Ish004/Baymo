# The Picked Design in the App — Design

Date: 2026-10-23
Builds on:
- `2026-10-23-vest-live-and-csv-file-design.md`;
- the follow-up "one way out per screen, signs as pills" (on branch `saved-data-export`).

Mockups: canvas https://claude.ai/artifact/2Xzbx3dttPfoY9D6adDQj7, row "I · Picked". The result screen follows the user's reference image (urgency card, "What we saw" with a heart-rate chart and a heartbeat close-up).

## 1. Purpose

Make the iOS prototype look and work like the picked mockups. Calm comes from facts:
- every part of the vest is shown working;
- problems are raised just in time, one at a time;
- a problem pauses the recording instead of restarting it;
- the result says what was seen and where, with an urgency level.

**Decision by the user (2026-10-23): parents now see their child's ECG** on the result screen, labelled against the child's own usual. This replaces the old rule "parents never see waveforms". The model's reasons stay doctor-only.

### Success criteria

- **Home:** a week strip, a "Next check" card and a "Today" card, no greeting. History and Profile are glass buttons; Emergency help sits at the bottom.
- **One "session" screen for the vest** covers checking, recording and checking the result. A problem pauses the timer, highlights only the affected block with its fix, and carries on by itself when fixed.
- **The result screen** shows:
  - an urgency card;
  - "What we saw" with a heart-rate chart over the whole recording against the child's usual range, highlighting stretches outside it;
  - a heartbeat close-up with the child's usual beat overlaid;
  - the signs as pills;
  - a not-a-diagnosis note.
- Liquid Glass on buttons and bars throughout the parent flow.
- All unit tests pass; the screens are checked by hand on the Simulator (UI tests are paused).

### Out of scope

- The real BLE adapter.
- The doctor's screens, apart from what shared views change.
- The CSV/Other-device path, apart from reaching the new result screen.
- The ML model.
- Clinical wording approval: every new parent-facing medical sentence stays a draft (`CareText.isApproved == false` or the existing draft badge).
- Persisting findings: they are recomputed from the stored recording and baseline.

## 2. Look

Neutral, like the current prototype:
- system grouped background, white cards with radius 22–28;
- the accent is the asset `AccentColor`, darkened to `#1B6F7E` in light mode for contrast;
- SF Pro.

Liquid Glass with the iOS 26+ SwiftUI API (the app targets iOS 27):
- **Primary buttons:** `.buttonStyle(.glassProminent)` tinted with the accent.
- **Secondary buttons:** `.buttonStyle(.glass)`.
- **Toolbar buttons:** History, Profile, Stop, sound and SOS (SOS tinted red).
- `.glassEffect()` where a non-button needs it.

Status colours, each paired with a shape:

| Meaning | Colour | Shape |
| --- | --- | --- |
| Working | green | dot |
| Needs fixing / paused | amber | diamond or pause glyph |
| Waiting | grey | hollow circle |
| Emergency | red | — |

Colour is never the only signal.

## 3. Home

Top to bottom:

1. **Header.** The child's first name as the large title, today's date under it. On the right, glass circle buttons History (calendar icon) and Profile.
2. **Week strip.** Monday to Sunday of the current week.
   - Each day shows a date bubble, today filled with the accent, and one small marker per scheduled time that day:
     - filled accent dot: done, as usual;
     - amber diamond: done, with a change (status `unsure` or `abnormal`);
     - hollow grey: missed;
     - hollow accent: still to come today;
     - nothing for future days.
   - No caption under the strip. Tapping the strip opens History.
   - Slot rule (placeholder):
     - each recording is assigned to the closest scheduled time of its day;
     - a scheduled time more than 2 hours in the past with no recording is missed.
3. **Next check card.**
   - "NEXT CHECK", the time in large type with "Morning", "Afternoon" or "Evening" (before 12:00, before 17:00, otherwise).
   - "In 2 h 15 min · takes about N minutes".
   - The primary glass button "Start morning/afternoon/evening check" (`home.start`).
   - The line "Prescribed by your doctor: \(schedule summary). Reminder 15 minutes before."
   - While a check is due or snoozed, the card keeps today's existing due and snoozed wording and Snooze action, restyled.
4. **Today card.** One row per scheduled time today:
   - done: green check, "Done · looked as usual" or "Done · a change, see the result", with "View";
   - not yet: dashed circle, "Not yet";
   - missed: "Missed".
5. **Emergency help.** A red glass button at the bottom (`home.emergency`), opening the existing emergency sheet.

**Where Start goes:**
- With the vest, after its first 3 guided recordings, **Start goes straight to the session screen**. Its check stage is the just-in-time check, so the Get ready checklist is skipped.
- Guided recordings, another device, and the Other-device file path still go through Get ready.
- A small "Use another device" link under the Start button opens Get ready.

## 4. The session screen (vest)

One screen (`SessionView`) for sources that report status and control recording. It replaces `LiveCheckView`, `RecordView` and `SignalLostView` for those sources; `RecordingCheckView` stays for file and watch sources.

**Toolbar:**
- **Stop** (glass) on the left: a confirmation, then close the flow.
- **The title** "Morning/Afternoon/Evening check".
- **Sound** (glass): narrates state changes with a short system sound. It is off by default; a placeholder until the team picks sounds.
- **SOS** on the right.

**Timer card:**
- **Stepper:** 1 Check, 2 Recording, 3 Result.
  - done: green circle with a check;
  - current: accent circle with its number;
  - paused: amber circle with a pause glyph, labelled "Paused";
  - to come: grey outline.
- **Divider.**
- **Status line:**
  - "Checking the vest…" (accent);
  - "Recording · everything is working" (green);
  - "Paused at m:ss · recording so far is kept" (amber);
  - "Checking the recording…".
- **Ring:** time only, showing time left out of the prescribed or facilitator length ("left of 5:00").
  - Not started: the full length, grey.
  - Paused: the digits grey, an amber "Paused" pill under them, the arc amber.
  - Checking: a spinner in the ring.

**Blocks**, each a white card with a small caps label:
- **Sensors (full width):** a small vest diagram with 5 dots and "n of 5 touching skin". The loose ones are amber and ringed on the diagram.
- **Vest and Heartbeat signal (side by side):**
  - Vest: "Connected" or "Reconnecting…", with battery only if the source reports it (it doesn't today, so no battery line);
  - Heartbeat signal: "Detected · clear and steady", or "Waiting".
- **Movement (full width):** "Still", or "Settling…" with a meter and "5 calm seconds to go". The right side says "We'll tell you if \(child) moves too much".

**States:**
- **Check.**
  - The blocks fill in live from the status stream. The existing `LiveCheck` logic decides passed or failed, with the same timeout.
  - The first failing block is highlighted amber and opens with its fix (the existing `SignalLayer.problem` copy). Only one block is highlighted at a time.
  - When everything passes, the primary glass button "Start recording" (`signal.start`) appears under the blocks.
  - A check that times out shows the problem and "Check again" (`signal.checkAgain`).
- **Recording.**
  - The timer counts down one second at a time, but only while healthy: connected, every electrode touching, and no movement.
  - **Lost contact or disconnected:** pause. The affected block is highlighted with its fix; the others show "Waiting" when they depend on it. Recording carries on by itself as soon as the status is healthy again.
  - **Movement:** pause. When movement stops, a 5-second calm countdown shows in the Movement block, then recording carries on.
  - A pause longer than 2 minutes shows "Still not connecting" (or "Record again") as a secondary glass button. It discards the attempt and goes back to the check stage.
- **Checking the result.**
  - At 0:00, step 3 becomes current and the status reads "Checking the recording…".
  - The screen fetches and checks the recording and runs the analyzer, as `RecordingCheckView` does today for a source that controls recording.
  - On success it pushes the result. On failure it shows the problem in the affected block with "Record again", which goes back to the check stage.

**Pause vs restart (REC-4)** is still open with Dr. Winda and RCBE. The app pauses; the decision lives in one place (`SessionModel`) so restarting can come back.

### Simulator

`SimulatedVestSource`'s recording timeline changes to the pause semantics:
- **`signalLostDuringRecording`:** the loose electrode loses contact at 0.4 of the length and comes back 4 seconds later. `isRecording` stays true.
- **`movementDuringRecording`:** movement from 0.4 to 0.4 plus 3 seconds.
- **`vestDisconnectedDuringRecording` (new scenario, "Vest disconnected"):** disconnected at 0.4 and back 5 seconds later.
- **`changeInPart` (new scenario, "Change in part of the recording"):** the synthetic recording is at the resting rate except for a faster, slightly irregular stretch from 25% to 75% of its length, at 1.5× the resting rate.

The scenarios' timings are in wall-clock seconds after the event fraction, so a demo pause is visible whatever the recording length.

## 5. Findings: what we saw

`RecordingFindings` is pure, `nonisolated` and unit-tested. It is computed off the main actor from the checked recording, its `QualityReport`, the baseline and `AnalysisThresholds`.

- **`heartRateSeries`:** the time of each beat (seconds) and its heart rate (60 / RR interval), each smoothed as the median of 5 neighbouring beats, from the quality report's best lead.
- **`usualRange`:** the baseline heart rate ± `heartRateBorderline` (15%). It is nil without a baseline heart rate.
- **`segments`:** stretches where the smoothed rate is outside `usualRange`.
  - A stretch counts if it lasts at least `segmentMinimumSeconds` (placeholder 5 s).
  - Stretches less than 2 s apart merge.
  - Each has a start, an end and a direction (faster or slower).
- **`closeUp`:** a 6-second window of the primary lead's samples.
  - It starts 1 s after the first segment's start, or at the middle of the recording when there is no segment.
  - It carries the R-peak positions inside the window.
- **`usualBeat`:** the baseline recording's average beat on the same lead (`BeatAnalysis.averageBeat`), nil without one.
- **`summary`**, a sentence for parents and a draft:
  - one segment: "Between 0:30 and 1:00, the heartbeat was faster than \(child)'s usual range.";
  - several segments: "…, and N more times.";
  - a segment covering at least 90% of the recording: "Throughout the recording, the heartbeat was faster than …";
  - no segments and status noChange: "The heartbeat stayed in \(child)'s usual range for the whole recording.";
  - no segments but unsure or abnormal: "The heartbeat's rhythm or shape was different from \(child)'s hospital recording.";
  - no baseline heart rate: "We compared this recording with \(child)'s hospital recording."

**Analyzer rule.** `RuleBasedAnalyzer` gains a segment rule using the same computation (placeholders in `AnalysisThresholds`):
- segments totalling at least `segmentUnsureSeconds` (5 s) → at least unsure;
- segments totalling at least `segmentAlertSeconds` (10 s) outside the alert band (± `heartRateAlert`) → abnormal.

The rule adds a doctor-only reason. Existing scenario expectations must still hold; `changeInPart` must come out abnormal.

## 6. Result screen

**Toolbar:** title "Morning/Afternoon/Evening check" and SOS. The flow ends with the action bar below.

From the top:

1. **Urgency card.** A four-bar level icon (the current level and those below it filled; the colours run from green to amber), a title, and "Level n of 4 · levels set by \(child)'s doctor".
   - Placeholder mapping:
     - `noChange` → level 1 "Same as usual";
     - `unsure` and `abnormal` → level 3 "Contact your doctor today".
   - Levels 2 ("Mention it at the next visit") and 4 ("Go to the hospital now") exist in the scale but nothing triggers them yet.
   - All four titles are drafts, kept in `CareContent`.
2. **What we saw card.**
   - The summary sentence, with the times in bold.
   - "Heart rate · whole recording" with "beats per minute": a Swift Charts line of `heartRateSeries` over a light-green band for `usualRange` (labelled "Usual range"). Segments are shaded amber, with their time range labelled. The x axis runs 0:00 to the end in m:ss.
   - "Heartbeat close-up · m:ss–m:ss": the close-up samples on an ECG-paper grid (a light grid every 0.2 s and 0.5 mV, a darker one every 1 s). Today's trace is dark; the usual beat is drawn in light grey at each R peak in the window.
   - A legend: Today, \(child)'s usual beat, Usual range.
   - Without a baseline recording: no usual-beat overlay and no legend entry. Without a baseline heart rate: no band.
3. **Signs card.** The pills from the follow-up, with "What is \(child) experiencing today?", the info button, and the noted-signs feedback below them.
4. **Note field.** As now.
5. **Not-a-diagnosis note** (grey card with an info icon, draft): "This is not a diagnosis. Please show this to \(child)'s doctor. Using it to start or change medicine elsewhere could lead to the wrong treatment."
6. **Action bar.**
   - Level 1: the primary glass "Done" (`result.done`).
   - Level 3: secondary "What to do now", which opens a sheet with the existing contact-doctor tips and the emergency entry; primary "Call clinic", which dials the care team; and a plain "Done" (`result.done`) under them.

The emergency-sign card from the follow-up keeps appearing in the action bar when an emergency sign is ticked.

## 7. Tests

**Unit:**
- `RecordingFindings`:
  - a flat-rate recording has no segments and the "stayed" sentence;
  - a `changeInPart` recording has one faster segment near 25%–75%;
  - merging and the minimum length;
  - "throughout" at 90% or more;
  - nil band without a baseline;
  - a close-up window starting at the first segment;
  - `usualBeat` from the baseline.
- The analyzer segment rule (`changeInPart` → abnormal; existing scenarios unchanged).
- The urgency mapping.
- Slot assignment for the week strip and Today (done, change, missed after 2 h, upcoming).
- The simulator's pause timelines.
- `SessionModel`:
  - healthy → counts;
  - a paused status stops counting;
  - movement end → 5 calm seconds → resume;
  - pausing for over 2 minutes offers "Still not connecting".
  - Keep these in a pure model so they don't need a UI test.

**UI tests are paused while the design iterates** (user decision, 2026-10-23; the suite is skipped unless `TEST_RUNNER_RUN_UI_TESTS=1`). Don't add or update UI tests. Keep the existing accessibility identifiers (`home.start`, `signal.start`, `signal.checkAgain`, `result.done`, `symptom.*`), and add `home.weekStrip`, `home.today`, `home.emergency`, `result.heartRateChart` and `result.closeUp`, so the suite can come back later.

**By hand on the Simulator** (a separate device from the test simulator):
- Home shows the week strip, Next check and Today;
- Start → the session check → Start recording → result with both charts;
- the loose-electrode scenario during the check;
- signal lost, movement and vest disconnected during the recording: each pauses, highlights one block and carries on;
- `changeInPart` → level 3 and Call clinic;
- History opens from the History button and from the strip.
