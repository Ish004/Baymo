# Changes from the Doctor Interview — Design

Date: 2026-10-27
Source: the summary of the call with Dr. Winda and Dr. Eki (RSAB Harapan Kita, via Pak Ihsan), and decisions made with the user on 2026-10-27.
Builds on: `2026-10-23-picked-design-in-app-design.md` and everything on `main` at `5d53876`.

Mockups (local, not committed): `.superpowers/brainstorm/4976-1793070815/content/`
- `journal-flow.html`: noting a sign, recording during signs, the day in History. Approved.
- `doctor.html`: the doctor's home, a recording, the diary. Approved.
- `schedule.html`: **out of date.** It shows "Once / Twice" and a "Has Ish been resting?" screen. Both were replaced (§3, §3.7). Where a mockup and this document disagree, this document wins.

## 0. Changes made after the first build (user decisions, 2026-10-27)

These supersede the sections they name. Everything else below still holds.

- **No migration (§6.1).** SwiftData models changed in place; data starts from scratch in `ECG-2.store`.
- **Tests (§7).** Unit tests only for check counting (`PlanChecks`), reminders, diary parsing and `BeatIntervals`; no UI tests.
- **Navigation.** A tab bar: Home, History, Profile. Emergency help is the red button top right on Home.
- **Home (§3.5).**
  - The day card is titled "Journal". Checks not done yet sit at the top with a dashed circle; done checks, extras, during-signs recordings and notes follow in time order. No "n of N checks done" line.
  - No reminder times, no "It's time to record" and no Snooze on Home for at-rest plans: reminders are notifications only, and Snooze lives in the notification. Set-times plans keep their due state and times.
  - The large name and the week stay as before; the week moves down with the list when it's pulled, so the name never slides under it.
- **Counting (§3.2).**
  - No minimum gap between checks: every scheduled recording counts as the next check until the day's number is reached; extras only come after.
  - "N times a week" and the new **"N times a month"** count any number of recordings a day until the block's N is reached. A month block runs from the plan's start day to the day before the same day next month. Home shows "1 of 2 this week" / "this month".
  - The doctor types the weekly or monthly number in a number field (any whole number from 1).
- **Diary (§4.1–§4.5).**
  - "Add a note" opens one screen ("New note"): the sign pills (optional), the microphone and a note field ("Anything else?"). No "Is it still happening?", no start-time picker, no activity pills. A note with no signs is fine.
  - No live emergency banner while ticking. After Save, advice follows from the ticked signs plus signs written in the note (keyword reading), as in §4.2 step 4; the entry keeps only what was ticked. Emergency help stays in the toolbar throughout.
  - The child's usual day and per-day routine (§4.5) are removed entirely.
- **History.**
  - The day list shows done checks, missed checks (a day is missed only once it has ended), extras, during-signs recordings and notes; checks not yet done are left to Home's journal.
  - The parent can delete recordings and notes (swipe left or long press, with a confirmation). A deleted check becomes Not yet / Missed again; a linked note loses its link.
- **Intervals (§5.2).** PR and QRS show "—" above 180 bpm (draft threshold, ask RSAB), and beats are aligned on one wave of the QRS before averaging.

## 1. Purpose

The interview changes who the app is for, and gives us the shape of its schedule, its diary and the doctor's view. The team left three questions open: who we design for, recording during symptoms, and the journal. **The user wants to bring the team an assembled answer rather than wait** (decision 2026-10-27). The audience for this iteration is the team.

What the interview says, in short:
- Home ECG monitoring is for children with arrhythmia, plus children with a heart condition that carries an arrhythmia risk.
- At home they would record once or twice a day, at rest, at no fixed clock time.
- Doctors already ask families to keep a paper diary of symptoms and daily routine. They say there is "no proper system" for it.
- An ECG taken during symptoms is very useful to them.
- Doctors want soft copies: heart rate, PR, QRS and RR, the six limb leads shown separately, and the history, on a phone.

**Decisions by the user (2026-10-27):**
- Build an assembled version of the three team questions.
- The demo child is **Ish**.
- In the diary, **signs come first**. The daily routine is optional.
- Diary entries can be **spoken**. An on-device model picks out the signs. **English only**: neither Apple's on-device language model nor its on-device speech transcriber supports Indonesian on iOS/macOS 27. This was checked on this Mac with `SystemLanguageModel.default.supportedLanguages` and `SpeechTranscriber.supportedLocales`.
- The diary is shared. Parent and doctor see the same entries: the parent's words, the parts picked out as signs, and the sign cards the parent confirmed. There are no separate AI "insights".
- The plan is flexible: every day, every other day, chosen days of the week, or **N times a week**; 1–3 recordings a day; until a date.
- Get ready stays a **simple checklist**: rested, still, and the device items it already has. There is no separate question screen.
- Importing paper ECGs is the next iteration.

### Success criteria
- **Who it's for.** The demo child is Ish, 6, with supraventricular tachycardia. The sign list and the condition list are about arrhythmia.
- **Recording plan.** The doctor can set:
  - any of the four day rules;
  - 1–3 recordings a day;
  - "at rest, any time of day" or "at set times";
  - an end date.

  Home, History, the week strip and the reminders all follow the plan.
- **Noting a sign.** A parent can note a sign from Home by tapping or speaking:
  - still happening, with an emergency sign: shows Get help now;
  - still happening, with any other sign: offers a recording during signs;
  - over: just saves.
- **Who sees the diary.** The parent sees it in Today and in the History day view. The doctor sees it in Diary, in each recording, and in the PDF.
- **Doctor's recording view.** It shows I, II, III, aVR, aVL, aVF and V1 as separate strips on paper grid, with heart rate and RR, PR and QRS intervals.
- **PDF.** The doctor can export a PDF of everything since the last visit.
- **Tests.** All unit tests pass. The screens are checked by hand on the Simulator.

### Out of scope
- Paper ECG import (digitising photos or scans). That is the next iteration.
- The doctor's own app or device, i.e. variant B. Everything stays on the parent's phone behind the clinic PIN.
- Voice and the on-device model in Bahasa Indonesia.
- Babies and the age-based sign list for under-twos.
- The real BLE vest adapter and the ML model.
- Approval of clinical wording and thresholds. Every new parent-facing medical sentence and every new threshold is a draft (§1 Constraints).
- The existing mismatch "abnormal → Get help now" versus the "contact your doctor" description (`Models.swift:188-194`, `:726`).
- An Apple Watch app.

### Constraints
- **Platform.** iOS 27, SwiftUI, Swift 5 language mode, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. Signal and parsing code that runs off the main actor is `nonisolated`, as `RecordingFindings` is today. The project uses file-system-synchronized groups, so new files need no project edits. No third-party dependencies.
- **Drafts.** New clinical wording goes through `CareContent` with `isApproved: false`, or carries the existing `DraftBadge`. New thresholds are named constants with a doc comment saying "draft, ask RSAB".
- **Naming the child.** Copy uses the child's name and never "he" or "she".
- **Language.** All strings go through `String(localized:)`.
- **Git.** Commits are authored by danilmvv, with no `Co-Authored-By` or other trailers. Don't push unless asked.
- **UI tests are paused.** Don't add or update XCUITests. Unit tests must pass.
- **Local experiments.** `ECG/Shared/HeartBuddy.swift`, `ECG/Shared/ParticleHeart.swift` and the `HeartBuddy` edit in `HomeView.swift` are local experiments. They are never committed by this work.

## 2. Who it's for

### 2.1 Conditions
`HeartCondition` (`Models.swift:3-21`) gains rhythm problems, listed first. The doctor's picker in `ChildDetailsFields` shows two groups:
- **Rhythm problems:**
  - `supraventricularTachycardia`: "Supraventricular tachycardia (SVT)";
  - `slowHeartRate`: "Slow heart rate (bradycardia)";
  - `heartBlockOrPacemaker`: "Heart block or pacemaker";
  - `extraBeats`: "Extra beats (PACs or PVCs)".
- **Heart conditions with a rhythm risk:**
  - `leftAtrialIsomerism`: "Left atrial isomerism";
  - the four existing cases;
  - `other`.

`CareContent.firstAidSteps(for:)` keeps returning placeholders for every case.

### 2.2 Demo child: Ish
`DemoData.child` changes:
- **Name:** "Ish". There is no family name, so `firstName` is "Ish".
- **Condition:** `supraventricularTachycardia`.
- **Unchanged:** birth date 2020-03-12, resting heart rate 104, the care team, length 5 min, lying on the back.
- **Plan and history:** §6.2.

### 2.3 Signs
The sign list moves from congenital heart disease to arrhythmia, following the doctors' list for children over about two. **The titles, examples and tiers are drafts** (`symptomWordingApproved` stays false). Raw values of the cases we keep don't change, so stored data still decodes. Unknown raw values from older data are dropped on load.

| Case (raw value) | `title` | `shortTitle` | `example` (draft) | Tier (draft) |
|---|---|---|---|---|
| `racingHeart` | Heart racing or pounding | Racing heart | (existing) | contactTeam |
| `fainted` | Fainted or nearly fainted | Fainted or nearly | Passed out, or very dizzy and had to lie down. | emergency |
| `suddenlyWeak` (new) | Suddenly weak or floppy | Suddenly weak | Had to sit or lie down at once, or fell. | contactTeam |
| `chestPain` | Says their chest hurts | Chest pain | (existing) | contactTeam |
| `breathing` | Short of breath | Breathless | Breathing fast or hard, even at rest. | contactTeam |
| `seizure` (new) | Had a seizure (fit) | Seizure | Stiffened or jerked and didn't respond. | emergency |
| `tiresQuickly` | Tires quickly | Tires quickly | (existing) | noteForDoctor |
| `fever` | Fever | Fever | (existing) | noteForDoctor |
| `worried` | I'm worried, even if nothing fits | I'm worried | (existing) | contactTeam |

- `blueLips`, `paleSweaty`, `puffy` and `tummy` are removed.
- The order on screen is the table order.
- `tierNeedsRSABDecision` covers every case.

**What each tier does** (the existing code only acts on `emergency`):
- **emergency:** shows the existing `EmergencySignCard`, which opens `EmergencyView`. In the diary, no recording is offered (§4.2).
- **contactTeam:** the diary's "after saving" screen offers "Call <care team>". On a during-signs recording, the urgency is at least `contactDoctor` (§4.3).
- **noteForDoctor:** the sign is saved and shown to the doctor. Nothing else happens.

### 2.4 What the app compared
`NotADiagnosisCard` gets one more draft sentence above the existing text: "We compared heart rate, rhythm and beat shape with \(name)'s hospital recording. The app doesn't look for ST changes." Put the text in `CareContent` with `isApproved: false`.

## 3. Recording plan

### 3.1 Model
A new value type `RecordingPlan` replaces `ChildProfile.recordingTimes`. `durationMinutes` and `position` move into the plan.

**Plans are versioned** (ruling 2026-10-27, from the builder check). Each save of the plan form adds a version that takes effect today. If a version already starts today, the save replaces it. Each past day is judged by the version that was in force on that day. So editing the plan never rewrites past checks, missed days or extras.

```swift
struct RecordingPlan {
    var effectiveFrom: Date            // start of the day this version took effect
    var until: Date                    // last day (inclusive) this version expects checks: the next visit when it was saved
    var days: PlanDays                 // see below
    var perDay: Int                    // 1...3; fixed at 1 for .timesPerWeek
    var timing: PlanTiming             // .atRest or .setTimes([Date]) (hour and minute only, count == perDay)
    var durationMinutes: Int           // 5, 10, 15
    var position: RecordingPosition
}
enum PlanDays { case everyDay, everyOtherDay, weekdays(Set<Int>), timesPerWeek(Int) }   // weekday 1 = Sunday (Calendar), N in 1...6
```

**Picking the version for a day.** A day uses the latest version with `effectiveFrom` ≤ that day. Days after that version's `until` expect nothing. Days before the first version expect nothing either.

**Visits are separate from plan versions:**
- The care plan stores `lastVisit` and `nextVisit`.
- "Since last visit" (§5) uses `lastVisit`.
- The plan form's "Until" field edits `nextVisit` and is copied into the new version's `until`.
- First-visit setup sets `lastVisit` to today.
- On the doctor's home, **"Start a new visit"** sets `lastVisit` to today, then opens the plan form so the doctor can set the next visit and adjust the plan.
- A plain edit through "Recording plan" keeps `lastVisit`.

**Other rules:**
- **Every other day** counts from the version's `effectiveFrom`.
- **Set times** go only with `everyDay`, `everyOtherDay` and `weekdays`. The form hides them for `timesPerWeek`.
- **Reminder times** belong to the parent, not the doctor, and aren't versioned. They are stored with the care plan: `reminderTimes: [Date]`, with count == the current version's `perDay`. For `.setTimes`, the reminders are the set times.

### 3.2 Counting checks (`.atRest`)
This logic is a pure function, `PlanChecks`, so it can be unit-tested like `DaySlots`.

**A recording day** is a day whose version (§3.1) expects checks: the day is on or before that version's `until`, and it matches `days`. For `timesPerWeek`, every such day is a recording day.

**"Weeks" for `timesPerWeek`** are 7-day blocks counted from the version's `effectiveFrom`, not Monday–Sunday (ruling 2026-10-27). A block cut short by `until`, or by the next version, has fewer days. It then expects `min(days, ceil(N × days / 7))` checks.

**When a recording counts as a check.** A saved recording counts if all of these hold:
1. It isn't a during-signs recording (§4.3).
2. It is on a recording day.
3. That day's counted checks are fewer than `perDay`. For `timesPerWeek`, the block's counted checks are fewer than its expected number.
4. It is at least `minimumGapBetweenChecks` (3 h, draft, ask RSAB) after the previous counted check that day.

Every other recording is an **extra**. Matching runs in time order, so the first qualifying recordings count.

**Missed:**
- A recording day that has ended with fewer than `perDay` counted checks has `perDay − counted` missed checks.
- For `timesPerWeek`, a block that has ended short is "k short". No single day is missed.

**Expected checks** on a day are `perDay` on recording days and 0 otherwise. For `timesPerWeek`, a day has no fixed expectation; the block has its number. "Expected up to today" counts today in full.

**Due.** Today is due when a check is still open and now is at or after the reminder time for the next check (check k+1 uses `reminderTimes[k]`). Snooze works as today.

### 3.3 Set times (`.setTimes`)
The existing `DaySlots` logic stays as it is: matching windows, due window, Morning/Afternoon/Evening labels, extras. It now applies only on recording days of a `.setTimes` version, using that version's times. Set times are the fallback Dr. Eki described, for children whose signs follow a pattern.

### 3.4 Reminders
`ReminderScheduler` moves from repeating daily triggers to dated one-off requests:
- Requests cover the next 14 days. That is at most 42 requests, under iOS's 64-request limit.
- They are rescheduled on launch, after every saved recording, and when the plan or the reminder times change.
- A day with no open checks gets no request: not a recording day, already done, after `until`, or the block's number already reached.
- For `timesPerWeek`, the parent's reminder repeats daily until the block's number is reached.
- The body text, actions and snooze stay as they are.
- On Home, "Reminder 15 minutes before" becomes "Reminder at \(time)". Today it is wrong anyway: reminders fire on time.

### 3.5 Home and History
- **Next check card** (`.atRest`):
  - "\(n) more today" with "When \(name) has rested · about N min · reminder at HH:MM";
  - "All done for today", followed by the next recording day;
  - "Not a recording day", followed by the next recording day;
  - for `timesPerWeek`: "\(done) of \(expected) by \(last day of the block)", for example "2 of 3 by Sunday";
  - after `until`: "Plan ended on \(date)", with "Ask \(careTeam) at the next visit". Recording is still possible, as extras.

  The due and snoozed states stay. `.setTimes` keeps today's card.
- **Today card** (`DayCard`). For `.atRest`, rows read "Check k of n" instead of "Morning · 08:00". Diary entries and during-signs recordings sit among the rows in time order (§4.6). The summary sentences no longer assume two checks: today's "Both checks…" is hard-coded.
- **Week strip and History month.**
  - One marker per expected check, plus one per extra. Markers stay as they are: dot, diamond, grey ring, accent ring.
  - For `timesPerWeek`, a day shows markers only for recordings done.
  - Days with no expected checks show only extras.
  - Diary entries add no marker, so the strip stays readable.
- **History day view.** It shows one timeline: checks (including missed ones), extras, during-signs recordings and diary entries, in time order. For `timesPerWeek`, History shows "\(done) of \(expected) checks" for each past block. Where exactly it goes is the builder's call.
- **Accessibility labels** follow the new wording.

### 3.6 Doctor's plan form and setup
`ScheduleFields` becomes the "Recording plan" form. The setup step `.schedule` and the doctor's "Update the schedule", renamed "Recording plan", both use it. Fields:
- **Days:** Every day / Every other day / Some days of the week (seven weekday toggles) / A number of times a week (stepper 1–6).
- **Recordings a day:** stepper 1–3. Hidden for "times a week".
- **When:** "At rest, any time of day" (default) or "At set times", which shows one time picker per recording.
- **Until:** a date picker for `nextVisit`. The default is the current `nextVisit`, or 14 days after today if there is none. The footer reads "Usually the next visit".
- **Length and Position:** as today.
- **Saving** adds a plan version that takes effect today (§3.1).

Parent reminders:
- The setup step `.notifications` asks for one reminder time per recording a day. Defaults are 07:00, 16:00 and 19:00, in that order.
- Profile gets a "Reminders" row to change them.
- For `.setTimes`, reminders are the doctor's times and the step only asks for permission, as today.

### 3.7 Get ready and the session check
- **`ReadyItem`** gets a new first item, `.rested`: "Rested, not straight after sport", with detail "Running or sport just before makes the heart faster." `.calm` becomes "Calm and still". The order is rested, position, calm, deviceOn, switchedOn.
- **During-signs recordings** leave out `.rested`.
- **The vest session.** When the session screen opens directly (`startsAtSession`), Get ready is skipped. In that case the check stage (`.checking` / `.ready`) shows one line: "\(name) has rested and is lying still". For a during-signs recording it shows "\(name) should sit or lie still".
- **No question screen.**

## 4. Diary

### 4.1 Entry model
```swift
struct DiaryEntry: Identifiable {
    let id: UUID
    var startedAt: Date               // when the sign started
    var wasOngoing: Bool              // the parent said it was still happening when they noted it
    var loggedAt: Date
    var signs: Set<Symptom>
    var activity: DiaryActivity?      // what the child was doing
    var text: String                  // the parent's words, typed or spoken ("" if none)
    var isSpoken: Bool
    var highlights: [DiaryHighlight]  // a quote from `text` and the sign it led to
    var recordingID: UUID?            // the recording made during this sign, if any
}
enum DiaryActivity { case resting, justWokeUp, atSchool, playingOrSport, afterSport, eating, goingToSleep, somethingElse }
struct DiaryHighlight { var quote: String; var sign: Symptom }
```
- Highlights are found again in `text` when shown, case-insensitively. A quote that isn't found isn't highlighted.
- Removing a sign removes its highlights.
- The parent can edit or delete an entry from the History day view. The doctor can only read.

### 4.2 Noting a sign (mockup `journal-flow.html`, steps 1–5)
1. **Entry point.** Home's Today card ends with a secondary button, "Note a sign". The History day view has "Add a sign" for that day.
2. **"What's happening?"** shows the sign pills, multi-select, in table order. "I'm worried" is last. A microphone button sits at the top (§4.4). "Next" is enabled once at least one sign is picked.
3. **"Is it still happening?"** offers "Yes, right now" / "No, it's over" (`wasOngoing`), plus a "Started" date-and-time picker: up to 7 days back. The default is now for "Yes" and an hour ago for "No". This replaces the mockup's Now / Earlier (ruling 2026-10-27). A sign that started 20 minutes ago and is still going still gets the recording offer. Below are the activity pills (single select) and a text field, "Add a note (optional)", bound to `text`. Then Save.
4. **After Save.** The entry is stored first, then one of three branches follows:
   - **Still happening, with an emergency sign:** `EmergencyView`, the same "Get help now" content Home uses. No recording is offered.
   - **Still happening, no emergency sign:** an amber card, "Record now, if \(name) is calm". It explains that a recording while it's happening helps the doctor most, and what the chosen device takes: "Apple Watch: about 30 seconds · Vest: about N min". Buttons are "Record now" and "Not now, just save". If a sign is contactTeam, "Call \(careTeam)" is also shown. A line underneath says: "If it gets worse: fainting, a seizure or hard breathing, call 119." The wording is a draft.
   - **Over:** back to where the flow started, with the new entry visible.

### 4.3 Recording during signs
- "Record now" starts the usual `RecordingFlow` with context `.duringSigns`. The flow takes the same routes: the device choice, the first-3 guide, and `startsAtSession`. Only `.rested` is left out.
- The saved `RecordingEntry` gets:
  - `context = .duringSigns`;
  - `diaryEntryID`;
  - `symptoms` pre-filled from the entry.

  The diary entry gets `recordingID`.
- **The result:**
  - the title is "During signs";
  - the urgency is the more serious of the analysis result and the signs' tiers, mapped as emergency → getHelpNow, contactTeam → contactDoctor, noteForDoctor → asUsual;
  - the signs card shows the pre-filled pills, which the parent can still edit.

  Scheduled recordings keep today's behaviour.
- **The linked diary entry owns the signs** (ruling 2026-10-27). Editing the pills on the result, or in the recording's history detail, writes the same set to the entry and to `RecordingEntry.symptoms`, so the two never drift. Counts and lists use the entry and skip the linked recording's symptoms (§4.6).
- During-signs recordings never count as checks (§3.2).
- The analysis is unchanged. A fast heart rate against the baseline is exactly what the doctor wants to see.

### 4.4 Voice
**Language and availability.**
- The microphone button shows only when the app language is English and an English `SpeechTranscriber` locale is supported.
- If the locale's speech assets aren't installed, the app asks to install them through `AssetInventory`. While they download, the button shows progress.
- New Info.plist strings: `NSMicrophoneUsageDescription`. Add `NSSpeechRecognitionUsageDescription` if the API requires it (the builder checks).

**Listening:**
- A tap starts listening and shows the live transcript, with a Stop button.
- Audio is never stored. Only the final transcript becomes `text`, with `isSpoken = true`.

**Parsing:**
- A protocol `DiaryParser` has one method, `func parse(_ text: String, now: Date) async -> DiaryDraft`. `DiaryDraft` holds signs, startedAt or nil, isOngoing or nil (nil means not said), activity or nil, and highlights.
- `FoundationModelDiaryParser` is used when `SystemLanguageModel.default` is available. It uses a `LanguageModelSession` with guided generation (`@Generable`), so signs and activity can only be our raw values. Each highlight is a short quote from the text.
- `KeywordDiaryParser` is used when the model isn't available: older iPhones, Apple Intelligence turned off, or the Simulator on a Mac whose model isn't ready, which is the case on this Mac today. It is deterministic, matching English keywords and phrases to signs, activities and simple times ("this morning", "at 11", "an hour ago").

**Filling the form:**
- The draft pre-fills steps 2 and 3. A caption says "Filled in from what you said. Check before saving."
- The parent can change everything. Nothing is saved until Save.

**Ongoing.** When `isOngoing` is nil, step 3 defaults to "Yes, right now" only if the start time is within the last hour or not given. Otherwise it defaults to "No, it's over".

**Emergency.** If the draft has an emergency sign and isn't clearly over (`isOngoing != false`), a red "Get help now" banner appears at the top of the form at once, with "Call 119" and "Emergency help". It doesn't wait for Save.

**Facilitator panel.** Add "Use a sample voice note". It feeds a fixed transcript through the parser, for demos without a microphone.

### 4.5 The child's day (optional routine)
- A `UsualDay` is set once in Profile, as "\(name)'s usual day": wake time, sleep time, school (yes/no) and sport (yes/no).
- A `DayRoutine` overrides it for one date and has the same fields.
- The History day view shows an optional card, "\(name)'s day", with the usual day or the override, and an Edit button. If no usual day is set, the card says "Add \(name)'s usual day (optional)".
- Nothing prompts for it.

### 4.6 Where entries show
- **Parent:**
  - Home's Today card, in time order, as "Racing heart" with "11:20 · at school" and the sign's symbol in amber;
  - the History day timeline: the entry, its text with highlights, the sign chips, and a link to the during-signs recording.
- **Doctor:** Diary (§5.3), the recording detail ("Parent noted"), and the PDF.
- **Signs ticked on a recording's result** show in the doctor's diary too, read from `RecordingEntry.symptoms`. They are not copied into diary entries. This applies only to recordings without a linked diary entry, so one episode is never counted or listed twice.

## 5. Doctor side (mockup `doctor.html`)
Everything stays behind the clinic PIN, on the parent's phone.

### 5.1 Doctor home
`DoctorScreen` gets a summary at the top, "Since last visit · \(lastVisit)". It shows:
- checks done out of expected, up to today;
- changes: recordings whose status isn't No change;
- signs: diary entries plus recordings that have ticked signs and no linked diary entry;
- during-signs recordings;
- a small bar per day, showing checks done against expected, with days that have signs in amber.

Below it are rows:
- Recordings: the existing history;
- Diary;
- Recording plan, with a one-line summary;
- Baseline;
- Next visit (`nextVisit`);
- Start a new visit (§3.1);
- Child's details;
- Change clinic PIN.

Then "Export PDF since last visit", and the existing "Export all recordings" (CSV), then "Exit doctor mode".

### 5.2 Recording detail: leads and intervals
**Intervals.** At the top are four numbers: heart rate (bpm), RR (ms, median), PR (ms) and QRS (ms). A caption reads "Measured by the app on the average beat. Check on the trace." PR shows "—" when no consistent P wave is found, which is common during SVT.

**Strips.**
- The lead picker is replaced by stacked strips, one per lead, in the order I, II, III, aVR, aVL, aVF, V1.
- Leads come from `availableLeads`, plus V1 if stored.
- They are drawn with the existing grid and trace (`ECGGrid`, `RecordedECG`): 1 mV = 10 small squares, small square = 0.04 s.
- All strips scroll together horizontally, with the lead name at the left of each.
- An Apple Watch recording shows lead I only, with "Six limb leads need a vest recording".

**"Over baseline"** is a segmented control above the strips. For each lead both recordings have, it shows that lead's average beat over the baseline's average beat.

**Measurement.** A new pure `nonisolated` type, `BeatIntervals`, measures on lead II, or lead I when II isn't available:
- RR comes from the R peaks `BeatDetector` already finds.
- PR and QRS are measured on a longer average beat, from −0.30 s to +0.40 s around R. The existing `averageBeat` window (−0.1 to +0.15 s) is too short for PR.
- QRS onset and offset come from slope thresholds. P onset is searched for before QRS onset.
- The method is the builder's call, within the tests in §7.

**Below the strips:** "Parent noted" (sign chips and the diary text, if any), model reasons and the parent's note, as today. **Export** becomes a menu: CSV (existing) or PDF (this recording).

### 5.3 Diary for the doctor
- **The list** covers everything since `lastVisit`, newest first, with entries that have a recording marked. A filter by sign sits in the toolbar.
- **One card per entry:** date and time, the parent's words with highlights, sign and activity chips, and a link to the during-signs recording.
- **At the top, one plain count per sign**, with no model involved. For example: "Racing heart · 4 times · 3 after sport · mostly 10:00–12:00". "After sport" is the most common activity. The time range is the most common 2-hour block, cut at even hours.
- **The child's day.** The usual day is shown once, under the counts. Day groups show only that day's override (ruling 2026-10-27).

### 5.4 PDF
`VisitReportPDF` builds an A4 PDF, which the existing `ShareSheet` shares as "\(name) ECG \(lastVisit) – \(today).pdf". Pages:
1. **Summary:** child, condition, baseline (date, heart rate, device), the current plan, the since-last-visit counts, and a table of recordings (date and time, context, status, heart rate).
2. **Diary:** the usual day once at the top, then every entry with text, signs and activity, and that day's override where set.
3. **Baseline ECG.**
4. **One page per recording that is a change or during signs.**

**ECG pages:**
- A4 landscape at true scale: 25 mm/s and 10 mm/mV, with a 1 mV calibration pulse and paper grid.
- Seven leads (I, II, III, aVR, aVL, aVF, V1, or what exists) at up to 10 s each.
- A header with the date, context, status and the four interval numbers.

"Export → PDF" on a recording builds pages 3 and 4 for that recording only.

## 6. Data

### 6.1 Schema
Add `SchemaV2` with a migration stage from `SchemaV1`:
- **`CarePlanRecord`:** `lastVisit`, `nextVisit`, `reminderTimes`, and the usual day (optional fields).
- **New `PlanVersionRecord`**, one per plan version: effectiveFrom, until, days rule, weekdays, N, perDay, timing, set times, length, position.
- **V1 data migrates** to one version: `everyDay`, perDay = number of times (clamped to 1–3, first three times kept), `.setTimes(times)`, length and position as stored. A V1 store with no times gets `.atRest`, perDay 2, and default reminders. `effectiveFrom` and `lastVisit` = the baseline date; `until` and `nextVisit` = 14 days after today. Behaviour stays the same until the doctor changes the plan.
- **`RecordingRecord`:** `contextRaw` (default "scheduled") and `diaryEntryID`.
- **New:** `DiaryEntryRecord` and `DayRoutineRecord`.
- **`ECGDatabase`** gains load, insert, update and delete for diary entries and routines, mapped to the value types the way recordings are.

### 6.2 Demo data
- **Child:** Ish (§2.2).
- **Plan:**
  - one version: every day, twice, at rest;
  - reminders at 06:45 and 15:30;
  - `lastVisit` = `effectiveFrom` = 14 days ago;
  - `nextVisit` = `until` = `lastVisit` + 28 days.
- **History** covers the plan's start to yesterday, not only since Monday of last week. It keeps the existing pattern of mostly as usual, one change, one missed check and one extra.
- **Diary.** Add about 5 entries:
  - three "racing heart", two after sport and late morning;
  - one "tires quickly" on waking;
  - one entry spoken, with highlights.
- **Recordings during signs.** Add one, linked to a racing-heart entry, with a fast heart rate around 170 bpm. Add a simulated scenario if none produces it.
- **Usual day:** set, with one override.

## 7. Tests (unit only)
- **`PlanChecks`:**
  - each day rule: every other day from `effectiveFrom`, weekdays, and N a week in 7-day blocks, including a block cut short by `until` or by a new version;
  - perDay 1–3;
  - the minimum gap (a second recording 1 h later is extra, 4 h later counts);
  - during-signs recordings never count;
  - missed checks after the day or block ends;
  - nothing expected before the first version or after a version's `until`;
  - a new version leaves past days judged by the old one;
  - due after the next reminder time;
  - `.setTimes` still uses `DaySlots`.
- **Reminders:** the dated requests for given plans skip done days, non-recording days and full blocks, stop at the version's `until`, and stay ≤ 64.
- **Signs:** the new list, order and tiers. The tier → urgency mapping. A during-signs result takes the more serious of analysis and signs.
- **Diary:**
  - entries, highlights and recording links survive reopening the store;
  - deleting an entry clears the link from its recording;
  - editing a linked recording's signs updates the entry too;
  - a linked recording's signs aren't counted twice;
  - the ongoing defaults from a draft (`isOngoing` nil with a start 20 min ago gives "Yes"; 3 h ago gives "No");
  - highlight lookup is case-insensitive, and a missing quote gives no highlight.
- **`KeywordDiaryParser`:** fixed transcripts give the expected signs, activity, start time and highlights, including the sample voice note. `FoundationModelDiaryParser` maps a stubbed generated draft to `DiaryDraft`, and drops unknown values. The real model is not called in tests.
- **`BeatIntervals`:**
  - synthetic beats with known PR (120 and 160 ms) and QRS (60 and 80 ms) are measured within ±10 ms;
  - with no P wave, PR is nil;
  - noisy signals give sane values or nil;
  - RR matches the R peaks.
- **Doctor summary counts and per-sign diary counts** for a fixed dataset.
- **PDF:** page count for a fixed dataset; the ECG page's scale helper gives 25 mm/s and 10 mm/mV in points.
- **Migration:** a `SchemaV1` store opens as V2 with the mapped plan and its recordings intact.
- **Updated:** `SymptomTests` (count and order), `DaySlotsTests` (set times inside the plan dates), `HomeScheduleTests`, `ReminderTests`, `RecordingFlowTests` (demo history), `StorePersistenceTests` and `ECGDatabaseTests`.

**Checked by hand on the Simulator:**
- the plan form for each rule, with Home and the week strip following;
- noting a sign by tapping and by the sample voice note;
- all three branches after Save;
- a during-signs recording and its result;
- the History day timeline and the child's day;
- the doctor's home, a recording with seven strips, the diary;
- the PDF opened in the share sheet's preview.

## 8. Questions for the doctors (via Pak Ihsan)
- How long should a child rest before a recording?
- What is the minimum time between two checks on the same day (draft: 3 h)?
- The sign list and tiers in §2.3. In particular, is breathlessness an emergency, and which signs need a call the same day?
- How long should home recordings be (5, 10 or 15 min), given small children can't keep still?
- The app doesn't check ST changes. Is the wording in §2.4 right?
- Emergency first aid for arrhythmia, which the call didn't reach.
- Where do baselines live: the electronic record, or paper?
- Do they want the PR and QRS numbers from the app at all, or only the strips?

## 9. Left to the builder
- Layouts, spacing and component names beyond those named here.
- The migration mechanics.
- The prompt for the on-device model.
- The keyword lists.
- PDF typography.
- The bar chart drawing.
- How work splits into files.
- The method `BeatIntervals` uses (within the tests).
- Where the weekly "k short" line sits in History.
