# Changes from the Doctor Interview — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the iOS prototype toward children with arrhythmia: a flexible, versioned recording plan; a shared symptom diary (tapped or spoken, English only) with recordings during signs; and a doctor's view with six limb leads, intervals, a diary and a PDF.

**Architecture:** Pure, `nonisolated`, unit-tested logic (`PlanChecks`, `BeatIntervals`, parsers, summaries, PDF page plan) sits under thin SwiftUI views. `DemoStore` stays the one object screens talk to. SwiftData moves to `SchemaV2` with a migration from V1. On-device Speech and Foundation Models are wrapped behind small protocols so tests never touch them.

**Tech Stack:** Swift 5 mode, SwiftUI, SwiftData, Swift Testing, UserNotifications, Speech (`SpeechAnalyzer`/`SpeechTranscriber`), FoundationModels, UIKit PDF rendering (`UIGraphicsPDFRenderer`), PDFKit (tests only).

**Spec:** `docs/superpowers/specs/2026-10-27-interview-changes-design.md`

## Global Constraints

- **Platform.** iOS 27.0 deployment target. Swift 5 language mode. `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, so pure logic types are marked `nonisolated`, like `DaySlots` and `RecordingFindings`.
- **New files.** The project uses file-system-synchronized groups. New `.swift` files under `ECG/` and `ECGTests/` are picked up automatically, so never edit `project.pbxproj` to add files. Build settings (Info.plist keys) are the one exception, in Task 11.
- **No third-party dependencies.**
- **Strings.** Every user-facing string goes through `String(localized:)` or a `LocalizedStringKey` literal.
- **Drafts.** New clinical wording lives in `CareContent` with `isApproved: false`. New thresholds are named constants with the doc comment `/// Draft, ask RSAB.`
- **Naming the child.** Copy uses the child's name and never "he" or "she". The demo child is "Ish".
- **Commits.** Author danilmvv (already the repo's `user.name`), with no `Co-Authored-By` or any other trailer. Messages are plain English sentences, like the repo's history. Never push.
- **UI tests are paused.** Don't add, run or update XCUITests in `ECGUITests/`. Unit tests are Swift Testing (`import Testing`, `@Test`, `#expect`).
- **Local experiments.** Never commit `ECG/Shared/HeartBuddy.swift`, `ECG/Shared/ParticleHeart.swift` or `.claude/`. They don't exist in this worktree; keep it that way.
- **Unit test command.** `<Suite>` is the struct name.

  ```
  xcodebuild test -project ECG.xcodeproj -scheme ECG -destination 'id=61136236-B8AE-4F1D-A23B-26CFF94A05B8' -derivedDataPath build/UnitDD -only-testing:ECGTests/<Suite> 2>&1 | tail -25
  ```

  Use `-only-testing:ECGTests` for the full unit suite. Success ends with `** TEST SUCCEEDED **`.
- **Dates in tests.** Use a fixed Gregorian UTC calendar, as `DaySlotsTests` does. 2026-10-21 is a Wednesday.

## Review Focus

1. **Day boundaries and DST.** "Every other day", 7-day blocks and reminders must use calendar days, never `86400`-second arithmetic. A recording at 23:58 belongs to its own day. Task 2 has a test across the 2026-10-25 DST change in `Europe/Berlin`.
2. **Editing the plan mid-period.** A new plan version must never change how past days count (checks, missed, extras). Tests are in Tasks 2 and 3.
3. **One episode, counted once.** A during-signs recording linked to a diary entry must appear and count once. Editing its signs in either place must keep the two in sync. Tests are in Tasks 8 and 15.
4. **Speech or the model missing.** If either is unavailable, or the microphone is denied, the app must not crash and must not show a dead button. Either the mic is hidden, or the keyword parser takes over. Tests are in Tasks 10 and 11.
5. **Recordings with too little signal.** Apple Watch recordings (lead I only), short recordings and recordings with no P wave must give "—" or nil, never wrong numbers or a crash. This applies to intervals, the lead stack and the PDF. Tests are in Tasks 13, 14 and 16.

---

### Task 1: Arrhythmia signs, conditions, wording and the Get ready checklist

**Files:**
- Modify: `ECG/Model/Models.swift`. Change `HeartCondition`, `Symptom`, `SymptomTier` usage and `ReadyItem`, and add `UrgencyLevel` helpers.
- Modify: `ECG/Content/CareContent.swift`. Add `whatWeCompared(childName:)`.
- Modify: `ECG/Features/Recording/ResultParts.swift`. `NotADiagnosisCard` shows `whatWeCompared` above its text.
- Modify: `ECG/Features/Doctor/DoctorForms.swift`. The condition picker gets two sections.
- Modify: `ECG/Features/Recording/GetReadyView.swift`. Use `ReadyItem.checklist(duringSigns: false)`.
- Modify: `ECG/Features/Recording/SessionView.swift`. The check stage (`.checking`/`.ready`) shows one line: "\(name) has rested and is lying still". This is a `String(localized:)`.
- Modify: `ECG/Model/DemoData.swift`. Name "Ish", condition `.supraventricularTachycardia`, and the history's `.tummy` symptom becomes `.fever`.
- Test: `ECGTests/ECGTests.swift` (`SymptomTests`), `ECGTests/StorePersistenceTests.swift` ("Rakha Hidayat" becomes "Ish"), and a new `ECGTests/InterviewContentTests.swift`.

**Interfaces:**
- Produces:
  - `HeartCondition` cases, in this order: `supraventricularTachycardia, slowHeartRate, heartBlockOrPacemaker, extraBeats, leftAtrialIsomerism, tetralogyOfFallot, ventricularSeptalDefect, atrialSeptalDefect, transposition, other`;
  - `static var rhythmProblems: [HeartCondition]`, the first four;
  - `static var withRhythmRisk: [HeartCondition]`, the rest.
- Produces: `Symptom` cases in the spec §2.3 table order: `racingHeart, fainted, suddenlyWeak, chestPain, breathing, seizure, tiresQuickly, fever, worried`. Titles, short titles and examples are verbatim from the table; the four "(existing)" examples stay. Symbols: `fainted` keeps "figure.fall", `suddenlyWeak` uses "figure.roll" and `seizure` uses "bolt.fill"; if a symbol name doesn't exist in the SDK, pick the nearest that does. `tierNeedsRSABDecision` is true for every case.
- Produces:
  - `UrgencyLevel.level(for tier: SymptomTier) -> UrgencyLevel`: emergency → getHelpNow, contactTeam → contactDoctor, noteForDoctor → asUsual;
  - `UrgencyLevel.severity: Int`: asUsual 0, contactDoctor 1, getHelpNow 2;
  - `static func mostSerious(_ levels: [UrgencyLevel]) -> UrgencyLevel`, which returns `.asUsual` for an empty list.
- Produces: `ReadyItem` cases `rested, position, calm, deviceOn, switchedOn`, plus `static func checklist(duringSigns: Bool) -> [ReadyItem]`.
  - `rested`: title "Rested, not straight after sport", detail "Running or sport just before makes the heart faster.", symbol "sofa.fill".
  - `calm`: title "Calm and still".
- Produces: `CareContent.whatWeCompared(childName: String) -> CareText`. The text is "We compared heart rate, rhythm and beat shape with \(childName)'s hospital recording. The app doesn't look for ST changes.", with `isApproved: false`.

- [ ] **Step 1: Write the failing tests** in `ECGTests/InterviewContentTests.swift`:

```swift
struct InterviewContentTests {
    @Test func signsAreTheArrhythmiaList() {
        #expect(Symptom.allCases == [.racingHeart, .fainted, .suddenlyWeak, .chestPain, .breathing, .seizure, .tiresQuickly, .fever, .worried])
        #expect(Symptom.signs.count == 8)
        #expect(Symptom(rawValue: "blueLips") == nil)
        #expect(Symptom.allCases.allSatisfy(\.tierNeedsRSABDecision))
    }
    @Test func tiers() {
        #expect(Symptom.allCases.filter { $0.tier == .emergency } == [.fainted, .seizure])
        #expect(Symptom.allCases.filter { $0.tier == .noteForDoctor } == [.tiresQuickly, .fever])
        #expect(Symptom.allCases.filter { $0.tier == .contactTeam } == [.racingHeart, .suddenlyWeak, .chestPain, .breathing, .worried])
    }
    @Test func urgencyFromTiers() {
        #expect(UrgencyLevel.level(for: SymptomTier.emergency) == .getHelpNow)
        #expect(UrgencyLevel.level(for: SymptomTier.contactTeam) == .contactDoctor)
        #expect(UrgencyLevel.level(for: SymptomTier.noteForDoctor) == .asUsual)
        #expect(UrgencyLevel.mostSerious([.asUsual, .contactDoctor]) == .contactDoctor)
        #expect(UrgencyLevel.mostSerious([]) == .asUsual)
    }
    @Test func conditionsListRhythmProblemsFirst() {
        #expect(HeartCondition.rhythmProblems == [.supraventricularTachycardia, .slowHeartRate, .heartBlockOrPacemaker, .extraBeats])
        #expect(HeartCondition.allCases == HeartCondition.rhythmProblems + HeartCondition.withRhythmRisk)
        #expect(HeartCondition.withRhythmRisk.first == .leftAtrialIsomerism)
        #expect(HeartCondition.withRhythmRisk.last == .other)
    }
    @Test func checklistLeavesOutRestedDuringSigns() {
        #expect(ReadyItem.checklist(duringSigns: false) == [.rested, .position, .calm, .deviceOn, .switchedOn])
        #expect(ReadyItem.checklist(duringSigns: true) == [.position, .calm, .deviceOn, .switchedOn])
        #expect(ReadyItem.rested.title(for: .vest, position: .lyingOnBack, childName: "Ish") == "Rested, not straight after sport")
        #expect(ReadyItem.calm.title(for: .vest, position: .lyingOnBack, childName: "Ish") == "Calm and still")
    }
    @Test func whatWeComparedIsADraft() {
        let text = CareContent.whatWeCompared(childName: "Ish")
        #expect(text.text.contains("doesn't look for ST changes"))
        #expect(text.isApproved == false)
    }
    @Test func theDemoChildIsIsh() {
        #expect(DemoData.child.name == "Ish")
        #expect(DemoData.child.firstName == "Ish")
        #expect(DemoData.child.condition == .supraventricularTachycardia)
    }
}
```
Check `CareText`'s property names (`text`, `isApproved`) in `CareContent.swift:5-26` and adapt the test if they differ. In `SymptomTests`, replace the "10 signs" and "emergency signs first" tests with nothing: `InterviewContentTests` covers them.

- [ ] **Step 2: Run the tests.** `-only-testing:ECGTests/InterviewContentTests`. Expected: build failure, because the new cases and members don't exist.
- [ ] **Step 3: Implement.** Make the changes listed under Files.
  - In `ChildDetailsFields`, the condition `Picker` uses `Section("Rhythm problems")` and `Section("Heart conditions with a rhythm risk")`.
  - Every `switch` over `Symptom` drops the removed cases.
  - `DemoData` history's `.tummy` becomes `.fever`, keeping the note.
  - Fix any other compile errors from removed symptom cases in the same way.
- [ ] **Step 4: Run the full unit suite.** `-only-testing:ECGTests`. Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: Commit.**
```bash
git add -A ECG ECGTests
git commit -m "Point signs, conditions and the demo child at arrhythmia, and add rested to Get ready"
```

---

### Task 2: The versioned recording plan and how checks count

**Files:**
- Create: `ECG/Model/RecordingPlan.swift`, containing `PlanDays`, `PlanTiming`, `RecordingPlan` and `PlanHistory`.
- Create: `ECG/Model/PlanChecks.swift`, containing `PlanDay`, `PlanBlock` and `PlanChecks`.
- Modify: `ECG/Model/DaySlots.swift`. `DaySlot` gains `var checkNumber: Int? = nil`.
- Modify: `ECG/Model/Models.swift`.
  - Add `nonisolated enum RecordingContext: String, Sendable { case scheduled, duringSigns }`.
  - `RecordingEntry` gains `var context: RecordingContext = .scheduled` and `var diaryEntryID: UUID? = nil`. These are the last stored properties, so existing initialisers keep compiling.
  - `PendingResult.entry(date:notes:symptoms:)` gains `context: RecordingContext = .scheduled, diaryEntryID: UUID? = nil`.
- Test: `ECGTests/PlanChecksTests.swift`.

**Interfaces:**
- Produces (spec §3.1, §3.2):
```swift
nonisolated enum PlanDays: Equatable, Sendable { case everyDay, everyOtherDay, weekdays(Set<Int>), timesPerWeek(Int) } // weekday: Calendar numbering, 1 = Sunday
nonisolated enum PlanTiming: Equatable, Sendable { case atRest, setTimes([Date]) }
nonisolated struct RecordingPlan: Equatable, Sendable {
    var effectiveFrom: Date
    var until: Date
    var days: PlanDays
    var perDay: Int
    var timing: PlanTiming
    var durationMinutes: Int
    var position: RecordingPosition
    /// Draft, ask RSAB.
    static let minimumGapBetweenChecks: TimeInterval = 3 * 3600
    func expectsChecks(on day: Date, calendar: Calendar = .current) -> Bool
}
nonisolated struct PlanHistory: Equatable, Sendable {
    private(set) var versions: [RecordingPlan]          // oldest first
    init(_ versions: [RecordingPlan])
    var current: RecordingPlan? { get }                 // the latest version
    func version(on day: Date, calendar: Calendar = .current) -> RecordingPlan?
    /// Starts `plan` at the start of its `effectiveFrom` day, replacing a version that starts the same day and dropping later ones.
    mutating func adopt(_ plan: RecordingPlan, calendar: Calendar = .current)
}
nonisolated struct PlanDay {
    var day: Date                 // start of day
    var plan: RecordingPlan?
    var expected: Int             // 0 on non-recording days and on every timesPerWeek day
    var checks: [DaySlot]         // expected checks with their state; on timesPerWeek days, the counted recordings
    var extras: [DaySlot]         // isExtra == true
    var duringSigns: [DaySlot]    // never counted
}
nonisolated struct PlanBlock: Equatable { var start: Date; var end: Date; var expected: Int; var done: Int } // end: last day, inclusive
nonisolated enum PlanChecks {
    static func day(_ day: Date, plans: PlanHistory, reminderTimes: [Date], recordings: [RecordingEntry], now: Date, calendar: Calendar = .current) -> PlanDay
    static func block(containing day: Date, plans: PlanHistory, recordings: [RecordingEntry], now: Date, calendar: Calendar = .current) -> PlanBlock?
    static func isDue(at now: Date, plans: PlanHistory, reminderTimes: [Date], recordings: [RecordingEntry], calendar: Calendar = .current) -> Bool
    static func nextRecordingDay(after day: Date, plans: PlanHistory, calendar: Calendar = .current) -> Date?
    static func isExtra(_ entry: RecordingEntry, plans: PlanHistory, reminderTimes: [Date], recordings: [RecordingEntry], calendar: Calendar = .current) -> Bool
    static func tally(from start: Date, through end: Date, plans: PlanHistory, reminderTimes: [Date], recordings: [RecordingEntry], now: Date, calendar: Calendar = .current) -> (done: Int, expected: Int)
}
```

**Rules not settled by the signatures:**
- **Which version a day uses.** `version(on:)` is the latest version with `effectiveFrom` ≤ the day. `expectsChecks` is true when the day is on or before `until` and matches `days`:
  - every other day: an even number of calendar days since `effectiveFrom`;
  - `timesPerWeek`: always true.
- **At-rest days.** The day's recordings with `context == .scheduled` are walked in time order. A recording counts when the day's counted checks are fewer than `perDay` and it is at least `minimumGapBetweenChecks` after the previous counted one. A counted check becomes `DaySlot(time: entry.date, state: .done(changed: entry.status != .noChange, entryID: entry.id), partOfDay: …, checkNumber: k)`.
  - Unfilled checks k+1…perDay have `time` = reminder `k` on that day, falling back to 23:59. `state` is `.missed` once the day is over (`now` ≥ the next day's start), `.next` for the first open check today, and `.upcoming` otherwise.
  - Every other scheduled recording that day is an extra.
- **Set-times days.** Delegate to `DaySlots.slots`/`extras`, passing the version's times as `[ScheduledTime]` and only `.scheduled` recordings.
- **`timesPerWeek` blocks.** Blocks are 7 calendar days from `effectiveFrom`. A block ends at the earliest of start + 6 days, `until`, or the day before the next version.
  - `expected = min(days, Int(ceil(Double(N * days) / 7)))`.
  - At most one recording a day counts, while the block's done count is below expected. Counted recordings are that day's `checks`, numbered within the block. `expected` per day is 0.
- **Days with no version, or after `until`.** Every `.scheduled` recording is an extra.
- **During signs.** `.duringSigns` recordings always go to `duringSigns`.
- **`isDue`.** It applies only to at-rest versions. Today must be a recording day with an open check: for `timesPerWeek`, the block isn't full and nothing has counted today. `now` must also be at or after `reminderTimes[countedToday]` on today, or there is no such reminder time. Set-times versions return false here; `DemoStore` keeps the `DaySlots` due window for them.
- **`tally`.** `done` is the counted checks in the range. `expected` is the sum of daily `expected`, plus the full `expected` of every `timesPerWeek` block that overlaps the range.

- [ ] **Step 1: Write the failing tests** in `ECGTests/PlanChecksTests.swift`.
  - Use a UTC calendar. Use `date(day, hour, minute)` for October 2026, as `DaySlotsTests` does.
  - Use `plan(_ days: PlanDays, perDay: Int, timing: PlanTiming = .atRest, from: Date, until: Date)` with length 5 and `.lyingOnBack`.
  - Use reminders `[date(1, 7), date(1, 16)]`.

  Tests:
  - `everyDayTwiceCountsTwoChecksThreeHoursApart`: recordings at 21 Oct 07:10, 08:00 and 15:30, now 21 Oct 20:00. Checks are done(07:10) and done(15:30) with `checkNumber` 1 and 2. The 08:00 recording is an extra.
  - `aSecondRecordingTooSoonIsAnExtra`: recordings at 07:00 and 08:00 → one check done, check 2 `.next` at 16:00, one extra.
  - `missedOnceTheDayIsOver`: recording at 20 Oct 07:00 only, now 21 Oct 09:00 → 20 Oct check 2 is `.missed`.
  - `everyOtherDayCountsFromTheVersionStart`: from 19 Oct → `expectsChecks` is true on 19, 21 and 23 Oct and false on 20 and 22 Oct.
  - `everyOtherDayAcrossDST`: with an `Europe/Berlin` calendar and the version from 24 Oct → true on 24 and 26 Oct, false on 25 Oct.
  - `weekdaysOnly`: `.weekdays([2, 4, 6])` (Mon, Wed, Fri), version from 19 Oct → `expected` is 2 on 21 Oct (Wed), 0 on 22 Oct (Thu), and a recording on 22 Oct is an extra.
  - `timesPerWeekBlocksStartAtTheVersion`: `.timesPerWeek(3)` from Sat 24 Oct → block(25 Oct) runs 24 to 30 Oct with expected 3.
    - Recordings on 24, 24 (again), 25 and 26 Oct → done 3. The second recording on 24 Oct is an extra.
    - A recording on 27 Oct is an extra because the block is full.
  - `aShortBlockExpectsFewer`: `.timesPerWeek(3)`, version 24 Oct to 26 Oct → block 24 to 26 Oct, expected 2 (ceil(9/7)).
  - `nothingExpectedOutsideAVersion`: before the first version and after `until`, `expected` is 0 and recordings are extras.
  - `aNewVersionLeavesThePastAlone`: version A (every day, twice, from 12 Oct) and version B (every day, once, adopted 21 Oct) → 20 Oct expected 2, 21 Oct expected 1, and `versions.count` 2. Adopting C on 21 Oct replaces B: `count` stays 2 and `current` is C.
  - `duringSignsNeverCount`: a `.duringSigns` recording at 07:00 → `duringSigns.count` 1, check 1 not done, not an extra.
  - `dueAfterTheNextReminder`: at rest, none counted → not due at 06:59, due at 07:00. After one counted at 07:10 → not due at 15:59, due at 16:00.
  - `setTimesStillUseDaySlots`: `.setTimes([date(1, 8), date(1, 18)])` and a recording at 08:05 → checks[0] done with `partOfDay` `.morning` and `checkNumber` nil.
  - `tallyCountsTodayInFull`: every day twice from 19 Oct, three counted recordings on 19 and 20 Oct, through 21 Oct → (done 3, expected 6).
- [ ] **Step 2: Run the tests.** `-only-testing:ECGTests/PlanChecksTests`. Expected: build failure.
- [ ] **Step 3: Implement** the types and the rules above.
- [ ] **Step 4: Run the tests.** `PlanChecksTests`, then the full unit suite. Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Add the versioned recording plan and how checks count under it"`

---

### Task 3: The plan in the store and on disk

**Files:**
- Modify: `ECG/Persistence/Schema.swift`.
  - Add `enum SchemaV2: VersionedSchema` (version 2.0.0) with `CarePlanRecord`, `PlanVersionRecord` and `RecordingRecord`.
  - Add a custom `MigrationStage` V1 → V2 to `ECGMigrationPlan`, and add `SchemaV2` to its `schemas`.
- Modify: `ECG/Persistence/ECGDatabase.swift`. Typealiases point at `SchemaV2`. Containers use `SchemaV2`. Map the new fields.
- Modify: `ECG/Model/Models.swift`. `ChildProfile` loses `recordingTimes`, `durationMinutes`, `position`, `scheduleSummary` and `nextScheduledTime`.
- Modify: `ECG/Model/RecordingPlan.swift`.
  - Add `var summary: String`.
  - Add `static func defaultPlan(startingOn: Date, calendar:) -> RecordingPlan`: every day, twice, at rest, until + 14 days, 5 min, `.lyingOnBack`.
- Modify: `ECG/Model/DemoStore.swift`, `ECG/Model/DemoData.swift`, and every call site the compiler flags:
  - `HomeView.swift`, `HistoryCalendarView.swift`, `SetupFlowView.swift`, `DoctorForms.swift`, `GetReadyView.swift`, `RecordingFlow.swift`, `ProfileView.swift`, `ReminderScheduler.swift`, `ResultView.swift`, `SessionView.swift`.
- Test: `ECGTests/ECGDatabaseTests.swift`, `ECGTests/StorePersistenceTests.swift`, `ECGTests/HomeScheduleTests.swift`, `ECGTests/RecordingFlowTests.swift`, `ECGTests/ECGTests.swift` (`RecordingDueTests`, `ReminderTests`), and a new `ECGTests/PlanMigrationTests.swift`.

**Interfaces:**
- Consumes: Task 2 types. `RecordingEntry.context` and `diaryEntryID`.
- Produces: `SavedPlan` gains `plans: PlanHistory`, `lastVisit: Date`, `nextVisit: Date`, `reminderTimes: [Date]`.
- Produces: `SchemaV2.PlanVersionRecord` holds `effectiveFrom`, `until`, `daysRaw` ("everyDay" / "everyOtherDay" / "weekdays" / "timesPerWeek"), `weekdays: [Int]`, `timesPerWeek: Int`, `perDay`, `timingRaw` ("atRest" / "setTimes"), `setTimes: [Date]`, `durationMinutes` and `positionRaw`.
- Produces: `SchemaV2.RecordingRecord` adds `contextRaw: String = "scheduled"` and `diaryEntryID: UUID?`.
- Produces on `DemoStore`:
```swift
var plans: PlanHistory
var lastVisit: Date
var nextVisit: Date
var reminderTimes: [Date]
var plan: RecordingPlan { get }                    // plans.current ?? RecordingPlan.defaultPlan(startingOn: lastVisit)
func adoptPlan(_ plan: RecordingPlan)              // effectiveFrom = today; also sets nextVisit = plan.until
func startNewVisit(at now: Date = .now)            // lastVisit = start of today
func planDay(_ day: Date, now: Date = .now) -> PlanDay
func block(containing day: Date, now: Date = .now) -> PlanBlock?
```
  `todaySlots`, `weeks(at:)`, `isRecordingDue`, `checkTime`, `openCheck`, `isExtra` and `nextRecording` keep their names. Underneath, they use `PlanChecks`:
  - **Set-times versions:** the existing `DaySlots` behaviour, including the −30/+60 min due window.
  - **At-rest versions:** due via `PlanChecks.isDue`.
  - **`checkTime`:** the next unfilled check's reminder time.
  - **`openCheck`:** today's first `.next` check.
  - **`weeks`:** built from `planDay`. `DaySlots.Day` stays `(day, slots, extras)`, with `slots` = `checks` and `extras` = `extras` + `duringSigns`.
- Produces: `DemoData.plan`, `DemoData.reminderTimes` (06:45 and 15:30) and `DemoData.lastVisit` (start of the day 14 days ago).
  - **`history()`** now covers `lastVisit` to yesterday.
  - **The default day** has two recordings, at about 07:0x and 15:4x.
  - **Special days:**
    - day 1: the morning check is unsure, with the existing note and `.tiresQuickly`;
    - day 3: a third recording at 08:40, which is an extra;
    - day 4: only the morning check, so the second is missed;
    - day 5: the evening check is unsure, with `.fever`.
  - **`blankChild`'s plan:** `RecordingPlan.defaultPlan(startingOn: today)`, with reminders at 07:00 and 16:00.
- `RecordingPlan.summary` format: `"\(days) · \(perDay) · \(timing) · \(length) min"`, with the `perDay` part omitted for `timesPerWeek`.
  - **days:** "Every day", "Every other day", short weekday symbols in Monday-first order joined by ", " (for example "Mon, Wed, Fri"), or "\(N) times a week".
  - **perDay:** "once a day", "twice a day" or "\(n) times a day".
  - **timing:** "at rest", or "at 08:00 and 18:00" with the times formatted `.shortened` and joined with a list format.

  Example: "Every day · twice a day · at rest · 5 min".

**Migration:** V1 → V2, following spec §6.1.
- One version: `everyDay`, perDay = clamp(times.count, 1…3), `.setTimes(first three times)`, the stored length and position.
- A V1 store with no times gets `.atRest`, perDay 2, and reminders at 07:00 and 16:00.
- `effectiveFrom` and `lastVisit` = start of the baseline date. `until` and `nextVisit` = start of today + 14 days.
- Recordings keep everything and get `contextRaw "scheduled"`.
- Use `willMigrate` to read the V1 values (they don't exist in V2) and `didMigrate` to write the V2 records. Any approach that passes the migration test is fine.

- [ ] **Step 1: Write the failing tests.**
  - **`PlanMigrationTests.v1StoreOpensAsV2`:**
    1. Create an on-disk V1 container in a temp folder (`ModelContainer(for: Schema(versionedSchema: SchemaV1.self), configurations: ModelConfiguration(url: …))`).
    2. Insert a V1 `CarePlanRecord` with times 08:00 and 18:00, length 10 and `halfSitting`, plus one `RecordingRecord`. Release it.
    3. Open the folder with `ECGDatabase.onDisk(at:)`.
    4. `loadPlan()!` has one version with `.everyDay`, perDay 2, `.setTimes` with 2 times, length 10 and `.halfSitting`. `lastVisit` is the start of the baseline date.
    5. `loadEntries()` has one entry with `context == .scheduled`.
  - **`PlanMigrationTests.v1StoreWithoutTimesBecomesAtRest`:** perDay 2, `.atRest`, `reminderTimes.count == 2`.
  - **`ECGDatabaseTests`:** two plan versions, the visits, the reminder times, and a recording with `.duringSigns` and a `diaryEntryID` all survive reopening. Replace the `recordingTimes` round trip test.
  - **`StorePersistenceTests`:** the demo has `plans.versions.count == 1` and `plan.timing == .atRest`. `adoptPlan` on a reopened store keeps the old version for past days: `planDay(yesterday).expected == 2` after adopting a once-a-day plan, and `planDay(today).expected == 1`.
  - **`HomeScheduleTests` and `RecordingDueTests`:** keep the set-times tests by giving the store a set-times plan: `store.adoptPlan(… .setTimes([8:00, 18:00]) …)` before acting, plus `store.reminderTimes`. Rewrite the "week strip goes back to the first recording" test against the demo's 14-day history.
  - **`RecordingFlowTests` demo history:** the history has 14 days with 2 counted checks each, except one missed check (day 4) and one extra (day 3). Use `store.planDay`.
- [ ] **Step 2: Run the tests.** The listed suites. Expected: build failures.
- [ ] **Step 3: Implement.**
  - `ReminderScheduler.scheduleDaily` takes `(child: ChildProfile, plan: RecordingPlan, reminderTimes: [Date])` for now and keeps its daily repeating triggers. Task 4 replaces it.
  - `ScheduleFields` edits the store's current plan as set times, length and position, saving through `adoptPlan`. Task 6 replaces it.
  - `ProfileView` and the setup summary show `store.plan.summary`.
- [ ] **Step 4: Run the full unit suite.** Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Keep the recording plan as versions in the store and migrate saved data to SchemaV2"`

---

### Task 4: Dated reminders that follow the plan

**Files:**
- Modify: `ECG/Features/Reminders/ReminderScheduler.swift`.
- Modify: `ECG/Model/DemoStore.swift`. Add `func rescheduleReminders()`. Call it after `save`, `adoptPlan`, `startNewVisit`, when `reminderTimes` changes, and when the app becomes active (`ECG/App/*`).
- Modify: `ECG/Features/Setup/SetupFlowView.swift` and `ECG/Features/Doctor/DoctorForms.swift`, replacing calls to `scheduleDaily`.
- Test: `ECGTests/ECGTests.swift` (`ReminderTests`).

**Interfaces:**
- Produces:
```swift
nonisolated struct PlannedReminder: Equatable { var id: String; var date: Date }   // id "plan-yyyyMMdd-k"
nonisolated static func plannedReminders(from now: Date, days: Int = 14, plans: PlanHistory, reminderTimes: [Date], recordings: [RecordingEntry], calendar: Calendar = .current) -> [PlannedReminder]
static func reschedule(child: ChildProfile, plan: RecordingPlan, reminders: [PlannedReminder]) async   // removes "plan-" and legacy "daily-" requests, adds one-off UNCalendarNotificationTriggers
```
- **Rules:**
  - For each day from today through today + 13, use the version in force on that day.
  - At-rest days use `reminderTimes`. Set-times days use the version's set times.
  - Reminder k on day d is planned only when all of these hold:
    - d expects checks (for `timesPerWeek`, the block isn't full);
    - k < perDay (k = 0 only, for `timesPerWeek`);
    - the counted checks on d are ≤ k;
    - its time is after `now`;
    - d is on or before the version's `until`.
- `DemoStore.rescheduleReminders()` does nothing when `isUITesting`, when running hosted tests (the `makeForLaunch` check), or when `!hasCompletedSetup`.
- Home's footer no longer says "Reminder 15 minutes before". That copy changes in Task 5.

- [ ] **Step 1: Write the failing tests** in `ReminderTests`. Replace the trigger-components test.
  - `remindersSkipDoneChecksAndThePast`: every day twice at rest, reminders 07:00 and 16:00, now 21 Oct 09:00, one counted check at 07:30. The first reminders are 21 Oct 16:00, then 22 Oct 07:00 and 22 Oct 16:00. The total count is 27 (1 + 13 × 2).
  - `onlyRecordingDaysGetReminders`: `.weekdays([2, 4, 6])` → every planned date's weekday is in {2, 4, 6}.
  - `aFullBlockStopsReminders`: `.timesPerWeek(2)` from 19 Oct, with counted recordings on 19 and 20 Oct, now 20 Oct 18:00 → no reminder before 26 Oct, then 26 Oct 07:00.
  - `remindersStopAtUntil`: `until` 23 Oct → no reminder after 23 Oct 23:59.
  - `setTimesUseTheDoctorsTimes`: `.setTimes([8:00, 18:00])` → reminders at 08:00 and 18:00, not at the parent's times.
  - `neverMoreThan64`: 3 a day at rest → count ≤ 42.
- [ ] **Step 2: Run the tests.** `-only-testing:ECGTests/ReminderTests`. Expected: failures.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.** Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: Commit.** `git commit -am "Schedule dated reminders that follow the plan"`. Use `git add -A ECG ECGTests` first if you added files.

---

### Task 5: Home and History follow the plan

**Files:**
- Modify: `ECG/Features/Home/HomeView.swift`: `WeekStrip`, `NextCheckCard`, `DayCard` and the accessibility labels.
- Modify: `ECG/Features/History/HistoryCalendarView.swift`. The month cells use `planDay`. The day view is a timeline of checks (including missed rows), extras and during-signs recordings. Past `timesPerWeek` blocks show "\(done) of \(expected) checks".
- Modify: `ECG/Model/DemoStore.swift`. Add `nextCheck(at:)`.
- Create: `ECG/Model/CheckCopy.swift`, holding the pure wording helpers below.
- Test: create `ECGTests/CheckCopyTests.swift`. Modify `ECGTests/HomeScheduleTests.swift`.

**Interfaces:**
- Produces:
```swift
nonisolated enum NextCheckStatus: Equatable {
    case due, snoozed(until: Date)
    case setTime(Date, PartOfDay)                       // set-times versions: today's card as it is now
    case remainingToday(Int, reminder: Date?)
    case doneToday(next: Date?)
    case notRecordingDay(next: Date?)
    case block(done: Int, expected: Int, ends: Date)
    case planEnded(Date)
}
func nextCheck(at now: Date = .now) -> NextCheckStatus        // DemoStore
nonisolated enum CheckCopy {
    static func rowTitle(for slot: DaySlot, expected: Int) -> String       // "Check 1 of 2" / "Morning · 08:00" / "Extra · 13:40" / "During signs · 11:24"
    static func daySummary(_ day: PlanDay, isToday: Bool) -> String
    static func reminderLine(_ reminder: Date?) -> String                  // "Reminder at 15:30" or ""
}
```
- **`daySummary` wording**, which replaces the hard-coded "Both checks…":
  - "\(done) of \(n) checks done so far." (today);
  - "All \(n) checks looked as usual." / "The check looked as usual." when n = 1;
  - "\(missed) of \(n) checks missed.";
  - "A change in check \(k), see the result.";
  - "No checks planned today." when expected is 0 and there are no recordings.

  Keep it to these sentences.
- **Card copy** (spec §3.5):
  - `.remainingToday`: title "\(n) more today", line "When \(name) has rested · about \(length) min · reminder at HH:MM".
  - `.doneToday`: "All done for today", "Next: \(weekday)".
  - `.notRecordingDay`: "Not a recording day", "Next: \(weekday)".
  - `.block`: "\(done) of \(expected) by \(weekday of ends)".
  - `.planEnded`: "Plan ended on \(date)", "Ask \(careTeam) at the next visit".
  - The "Record now" button always shows.
  - `.setTime`, `.due` and `.snoozed` keep today's layouts.

- [ ] **Step 1: Write the failing tests.**
  - **`CheckCopyTests`:**
    - `rowTitle` for an at-rest slot with `checkNumber` 2 and `expected` 3 is "Check 2 of 3";
    - a set-times morning slot at 08:00 → "Morning · 08:00";
    - `daySummary` with 3 expected, 3 done, all as usual → "All 3 checks looked as usual.";
    - 1 expected, 1 done → "The check looked as usual.";
    - 2 expected, 1 missed on a past day → "1 of 2 checks missed.";
    - expected 0 and no recordings → "No checks planned today.".
  - **`HomeScheduleTests.nextCheckStates`** with an injected `now` and plan:
    - every day twice at rest, nothing done, 10:00 → `.remainingToday(2, reminder: 16:00)`. Reminder 07:00 has passed, so the next reminder is shown.
    - both done → `.doneToday(next: tomorrow)`;
    - weekdays Mon/Wed/Fri on a Thursday → `.notRecordingDay(next: Friday)`;
    - `.timesPerWeek(3)` → `.block(done: 1, expected: 3, ends: …)`;
    - after `until` → `.planEnded(until)`;
    - a set-times plan → `.setTime(…)`.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement** the helpers and the views. The Today card lists `checks + extras + duringSigns` in time order. Diary rows come in Task 7.
- [ ] **Step 4: Run the full unit suite.** Then check the Simulator by hand:
  1. Build to the demo simulator `2F3584BC-E047-476B-94CF-BEDA272C218E` with `-skipSetup`.
  2. Check that Home shows "1 more today" or "2 more today", that the week strip has two markers per past day, and that History's day view lists missed rows.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Show checks by number on Home and History when the plan is at rest"`

---

### Task 6: The doctor's plan form, new visits and the parent's reminders

**Files:**
- Create: `ECG/Model/PlanDraft.swift`.
- Modify: `ECG/Features/Doctor/DoctorForms.swift`. `ScheduleFields` becomes `RecordingPlanForm`. `ScheduleEditView` becomes `RecordingPlanEditView`.
- Modify: `ECG/Features/Doctor/DoctorAccessView.swift`:
  - the row "Update the schedule" becomes "Recording plan";
  - add a "Next visit" row showing `nextVisit`;
  - add "Start a new visit", which asks for confirmation, calls `startNewVisit()`, then pushes `RecordingPlanEditView`.
- Modify: `ECG/Features/Setup/SetupFlowView.swift`. The `.schedule` step uses `RecordingPlanForm`. The `.notifications` step shows one `DatePicker` (hour and minute) per reminder when the plan is at rest.
- Modify: `ECG/Features/Profile/ProfileView.swift`. Add a "Reminders" row → `ReminderTimesView`, which is new and lives in the same file.
- Test: `ECGTests/PlanDraftTests.swift`.

**Interfaces:**
- Produces:
```swift
nonisolated struct PlanDraft: Equatable {
    enum DayRule: String, CaseIterable { case everyDay, everyOtherDay, someWeekdays, timesPerWeek }
    var rule: DayRule
    var weekdays: Set<Int>
    var timesPerWeek: Int        // 1...6
    var perDay: Int              // 1...3
    var atSetTimes: Bool
    var setTimes: [Date]         // kept at perDay entries
    var nextVisit: Date
    var durationMinutes: Int
    var position: RecordingPosition
    init(plan: RecordingPlan, nextVisit: Date)
    var canSave: Bool            // false for someWeekdays with no weekday
    func plan(effectiveFrom: Date) -> RecordingPlan
}
nonisolated enum ReminderDefaults { static func times(count: Int, calendar: Calendar = .current) -> [Date] }   // 07:00, 16:00, 19:00, first `count`
```
- **Behaviour of `PlanDraft`:**
  - Choosing `timesPerWeek` sets `perDay = 1` and `atSetTimes = false`.
  - Changing `perDay` pads `setTimes` with 08:00, 13:00 and 18:00, or truncates it.
  - `plan(effectiveFrom:)` sets `until = nextVisit`.
- **`RecordingPlanForm` fields**, in spec §3.6 order:
  - a Days picker; weekday toggles shown for "Some days of the week"; a stepper 1–6 for "A number of times a week";
  - a "Recordings a day" stepper, hidden for times a week;
  - When: "At rest, any time of day" / "At set times", with time pickers;
  - an "Until" `DatePicker` (date), with the footer "Usually the next visit";
  - Length and Position.
- **Saving** calls `store.adoptPlan(draft.plan(effectiveFrom: .now))`. If the timing changed to at rest and `reminderTimes.count != perDay`, it also sets `store.reminderTimes = ReminderDefaults.times(count: perDay)`.

- [ ] **Step 1: Write the failing tests** in `PlanDraftTests`:
  - a round trip: `PlanDraft(plan: p, nextVisit: d).plan(effectiveFrom: x)` equals `p` with `effectiveFrom` x and `until` d, for each `PlanDays` case;
  - choosing `timesPerWeek` forces perDay 1 and at rest;
  - `perDay` 3 with set times gives 3 times;
  - `canSave` is false for `someWeekdays` with an empty set;
  - `ReminderDefaults.times(count: 2)` gives 07:00 and 16:00;
  - `RecordingPlan.summary` for each rule matches the Task 3 format exactly: "Every day · twice a day · at rest · 5 min", "Mon, Wed, Fri · once a day · at 08:00 · 10 min", "3 times a week · at rest · 5 min".
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement** the form and wire it into setup, the doctor screen and Profile.
- [ ] **Step 4: Run the full unit suite.** Then on the Simulator: change the plan to "Some days of the week" and check that Home and the week strip follow it. Then start a new visit.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Let the doctor set a flexible plan and start a new visit, and the parent pick reminder times"`

---

### Task 7: The diary and noting a sign

**Files:**
- Create: `ECG/Model/Diary.swift`, with `DiaryActivity`, `DiaryHighlight`, `DiaryEntry`, `UsualDay`, `DayRoutine`, `NoteSignDraft` and `AfterSaveRoute`.
- Modify: `ECG/Persistence/Schema.swift`.
  - Add `DiaryEntryRecord` and `DayRoutineRecord` to `SchemaV2`. It isn't released yet, so editing it is fine.
  - Add the usual-day fields to `CarePlanRecord`: `usualWake: Date?`, `usualSleep: Date?`, `usualSchool: Bool`, `usualSport: Bool` and `hasUsualDay: Bool`.
- Modify: `ECG/Persistence/ECGDatabase.swift`.
  - Add `loadDiary() throws -> [DiaryEntry]` (newest first), `insertDiary(_:)`, `updateDiary(_:)` and `deleteDiary(id:)`.
  - Add `loadRoutines() throws -> [DayRoutine]`, `saveRoutine(_:)` and `deleteRoutine(on:)`.
  - `SavedPlan` gains `usualDay: UsualDay?`. `replaceAll` also takes `diary: [DiaryEntry] = []` and `routines: [DayRoutine] = []`.
- Modify: `ECG/Model/DemoStore.swift`. Add `diary`, `routines`, `usualDay`, `addDiaryEntry(_:)`, `updateDiaryEntry(_:_:)`, `deleteDiaryEntry(_:)` and `diaryEntries(on:)`.
- Create: `ECG/Features/Diary/NoteSignFlowView.swift`, containing `NoteSignFlowView`, `WhatsHappeningView`, `WhenView` and `AfterSaveView`.
- Modify: `ECG/Features/Home/HomeView.swift`.
  - The Today card gets a "Note a sign" button.
  - Diary rows sit among the check rows in time order: the sign's symbol in `.orange`, `shortTitle`s joined, and "HH:MM · \(activity title)".
- Test: `ECGTests/DiaryTests.swift`.

**Interfaces:**
- Produces (spec §4.1):
```swift
nonisolated enum DiaryActivity: String, CaseIterable, Identifiable, Sendable { case resting, justWokeUp, atSchool, playingOrSport, afterSport, eating, goingToSleep, somethingElse; var title: String; var symbol: String }
nonisolated struct DiaryHighlight: Equatable, Sendable { var quote: String; var sign: Symptom }
nonisolated struct DiaryEntry: Identifiable, Equatable, Sendable {
    var id = UUID(); var startedAt: Date; var wasOngoing: Bool; var loggedAt: Date
    var signs: Set<Symptom>; var activity: DiaryActivity?; var text: String; var isSpoken: Bool
    var highlights: [DiaryHighlight]; var recordingID: UUID?
    func highlightRanges() -> [(range: Range<String.Index>, sign: Symptom)]   // case-insensitive, first match per quote, skips quotes not found
}
nonisolated struct UsualDay: Equatable, Sendable { var wake: Date; var sleep: Date; var school: Bool; var sport: Bool }
nonisolated struct DayRoutine: Equatable, Sendable { var day: Date; var wake: Date; var sleep: Date; var school: Bool; var sport: Bool }
nonisolated struct NoteSignDraft: Equatable {
    var signs: Set<Symptom> = []; var isOngoing = true; var startedAt: Date; var activity: DiaryActivity?
    var text = ""; var isSpoken = false; var highlights: [DiaryHighlight] = []
    init(now: Date)
    static func ongoingDefault(startedAt: Date?, now: Date) -> Bool       // true when nil or within the last hour
    func entry(loggedAt: Date) -> DiaryEntry
}
nonisolated enum AfterSaveRoute: Equatable { case emergency, offerRecording(callTeam: Bool), done
    static func route(for entry: DiaryEntry) -> AfterSaveRoute }        // emergency if ongoing and any emergency sign; offerRecording if ongoing; else done
```
- **The flow** (spec §4.2, ongoing ruling):
  - **"What's happening?"** Pills come from `Symptom.allCases`, multi-select, using the existing pill style (see `ResultView.signsCard` and `FlowLayout`). "Next" needs at least one sign. Leave a slot at the top for the microphone button (Task 11).
  - **"Is it still happening?"** A segmented control: "Yes, right now" / "No, it's over". Then a "Started" `DatePicker` from 7 days ago to now, defaulting to now (Yes) or an hour ago (No), plus activity pills and a note field. Save calls `store.addDiaryEntry` first.
  - **`AfterSaveView` routes:**
    - `.emergency` presents the existing `EmergencyView`.
    - `.offerRecording` shows the amber card from the spec, with "Record now", "Not now, just save", "Call \(careTeam)" when `callTeam` is true, and the draft 119 line from `CareContent` (`isApproved: false`).
    - `.done` dismisses.
  - "Record now" calls an `onRecordNow: (DiaryEntry) -> Void` closure. In this task, Home opens the normal recording flow. Task 8 passes the context.
- **Deleting an entry** clears `diaryEntryID` on its linked recording, if any.

- [ ] **Step 1: Write the failing tests** in `DiaryTests`:
  - an entry with signs, activity, text, two highlights and a `recordingID` survives `ECGDatabase` reopening (on-disk temp folder, like `ECGDatabaseTests`);
  - deleting an entry linked to a recording clears the recording's `diaryEntryID`, through `DemoStore`;
  - `highlightRanges` finds "Beeping" in "the heart was beeping" case-insensitively, and skips a quote that isn't in the text;
  - `ongoingDefault`: nil → true, 20 min ago → true, 3 h ago → false;
  - `AfterSaveRoute`:
    - ongoing with `.fainted` → `.emergency`;
    - ongoing with `.racingHeart` → `.offerRecording(callTeam: true)`;
    - ongoing with `.fever` → `.offerRecording(callTeam: false)`;
    - not ongoing with `.seizure` → `.done`;
  - a usual day and one routine survive reopening.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.** On the Simulator, note a sign "Earlier" and see it in Today. Note "Racing heart", still happening, and see the amber card.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Add the diary and a way to note a sign from Home"`

---

### Task 8: Recording during signs

**Files:**
- Modify: `ECG/Features/Recording/RecordingFlow.swift`.
  - `RecordingFlow` gains `let context: RecordingContext` and `let diaryEntryID: UUID?`, set through `init(isPractice:context:diaryEntryID:)`.
  - `finish` saves with the context, the `diaryEntryID` and `symptoms` = the entry's signs.
  - `RecordingFlowView.init` passes them through.
- Modify: `ECG/Model/DemoStore.swift`.
  - `save` sets the diary entry's `recordingID`.
  - Add `setSigns(_ signs: Set<Symptom>, forRecording id: RecordingEntry.ID)` and `setSigns(_ signs: Set<Symptom>, forDiaryEntry id: DiaryEntry.ID)`. Each keeps the linked recording and entry identical.
  - `updateRecording` callers that change symptoms go through `setSigns`.
- Modify: `ECG/Features/Recording/GetReadyView.swift`: `ReadyItem.checklist(duringSigns: flow.context == .duringSigns)`.
- Modify: `ECG/Features/Recording/SessionView.swift`. The check-stage line becomes "\(name) should sit or lie still" during signs, and the title is "During signs".
- Modify: `ECG/Features/Recording/ResultView.swift`. The title is "During signs" for that context. The urgency comes from `ResultUrgency`. The sign pills write through `setSigns`.
- Modify: `ECG/Features/History/HistoryCalendarView.swift`. The parent's recording detail edits signs through `setSigns`, if it allows editing.
- Modify: `ECG/Features/Home/HomeView.swift`. `onRecordNow` opens `RecordingFlowView(context: .duringSigns, diaryEntryID: entry.id)`.
- Create: `ECG/Model/ResultUrgency.swift`.
- Test: `ECGTests/DuringSignsTests.swift`.

**Interfaces:**
- Produces: `nonisolated enum ResultUrgency { static func level(status: RecordingStatus, context: RecordingContext, signs: Set<Symptom>) -> UrgencyLevel }`.
  - For a during-signs recording, it returns `UrgencyLevel.mostSerious([.level(for: status)] + signs.map { .level(for: $0.tier) })`.
  - Otherwise it returns `.level(for: status)`.
- Consumes: Task 7 `DiaryEntry` and `DemoStore` diary API. Task 1 `UrgencyLevel` helpers and `ReadyItem.checklist`.

- [ ] **Step 1: Write the failing tests** in `DuringSignsTests`:
  - `ResultUrgency`:
    - noChange during signs with `.racingHeart` → `.contactDoctor`;
    - noChange scheduled with `.racingHeart` → `.asUsual`;
    - unsure during signs with `.fever` → `.contactDoctor`;
    - noChange during signs with `.seizure` → `.getHelpNow`.
  - **Saving through a flow:**
    1. `RecordingFlow(context: .duringSigns, diaryEntryID: entry.id).finish(with: pending, store:)` saves a recording with `.duringSigns`, the `diaryEntryID` and the entry's signs.
    2. The entry's `recordingID` is that recording.
    3. `PlanChecks` doesn't count it: `store.planDay(today).duringSigns.count == 1`.
  - `setSigns(forRecording:)` changes the linked entry's signs too, and `setSigns(forDiaryEntry:)` changes the recording's.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.** On the Simulator, go through "Racing heart" → Record now → the vest session → the result titled "During signs" with "Contact your doctor today".
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Record during signs, linked to the diary entry"`

---

### Task 9: History day timeline with the diary and the child's day

**Files:**
- Create: `ECG/Model/DayTimeline.swift`.
- Modify: `ECG/Features/History/HistoryCalendarView.swift`. The day view becomes a timeline and gets:
  - "Add a sign", which opens `NoteSignFlowView` with `startedAt` defaulting to 12:00 on that day, or now if the day is today;
  - edit and delete for diary entries (parent only);
  - a "\(name)'s day" card with Edit, which opens `DayRoutineEditor`.
- Create: `ECG/Features/Diary/DiaryViews.swift`, containing:
  - `DiaryEntryCard`: the text with highlights (an `AttributedString` with a background on each highlight range), sign and activity chips, and a link to the recording;
  - `DayRoutineEditor`;
  - `UsualDayEditor`.
- Modify: `ECG/Features/Profile/ProfileView.swift`. Add a "\(name)'s usual day" row → `UsualDayEditor`.
- Test: `ECGTests/DayTimelineTests.swift`.

**Interfaces:**
- Produces:
```swift
nonisolated enum TimelineItem: Identifiable { case check(DaySlot, expected: Int), extra(DaySlot), duringSigns(DaySlot), diary(DiaryEntry); var id: String; var time: Date }
nonisolated enum DayTimeline { static func items(day: PlanDay, diary: [DiaryEntry]) -> [TimelineItem] }   // sorted by time; diary entries of that day by startedAt
nonisolated enum RoutineCopy { static func line(usual: UsualDay?, override: DayRoutine?) -> String? }    // "Woke 06:30 · school · no sport · asleep 21:00"; override wins; nil when neither
```
  A during-signs recording appears once, as `.duringSigns`. Its diary entry links to it, and isn't merged into it.

- [ ] **Step 1: Write the failing tests** in `DayTimelineTests`:
  - mixed items come out in time order;
  - a linked diary entry and its recording give exactly one `.diary` and one `.duringSigns`;
  - `RoutineCopy.line` returns the override when present, the usual day otherwise, and nil when neither is set.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.** On the Simulator, check the day view timeline, adding a sign to a past day, and editing the child's day.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Show the diary and the child's day in History"`

---

### Task 10: Parsing what the parent said

**Files:**
- Create: `ECG/Diary/DiaryParsing.swift`, containing `DiaryDraft`, `DiaryParser`, `KeywordDiaryParser` and `DiaryParsers`.
- Create: `ECG/Diary/FoundationModelDiaryParser.swift`.
- Modify: `ECG/Model/Diary.swift`. Add `NoteSignDraft.apply(_ draft: DiaryDraft, now: Date)`.
- Test: `ECGTests/DiaryParsingTests.swift`.

**Interfaces:**
- Produces:
```swift
nonisolated struct DiaryDraft: Equatable, Sendable { var signs: Set<Symptom>; var startedAt: Date?; var isOngoing: Bool?; var activity: DiaryActivity?; var highlights: [DiaryHighlight] }
protocol DiaryParser: Sendable { func parse(_ text: String, now: Date) async -> DiaryDraft }
nonisolated struct KeywordDiaryParser: DiaryParser { var calendar: Calendar = .current }
struct FoundationModelDiaryParser: DiaryParser {
    @Generable struct Generated { /* signs: [String] guided to Symptom raw values; activity: String? guided to DiaryActivity raw values;
                                     startedAtHour: Int?; startedAtMinute: Int?; startedMinutesAgo: Int?; isOngoing: Bool?; highlights: [GeneratedHighlight] (quote, sign) */ }
    static func draft(from generated: Generated, text: String, now: Date, calendar: Calendar) -> DiaryDraft   // drops unknown values and quotes not in text
}
enum DiaryParsers {
    static let sampleVoiceNote = "At PE Ish said the heart was beeping and had to sit down. It stopped after a few minutes."
    static func best() -> any DiaryParser    // FoundationModelDiaryParser when SystemLanguageModel.default.isAvailable and supports English, else KeywordDiaryParser
}
```
- **`KeywordDiaryParser`.** English, lowercase phrase matching. Each match adds a highlight with the phrase exactly as it appears in the text. The lists are drafts.
  - **Signs:**
    - racingHeart: "racing", "pounding", "beeping", "heart is fast", "heart was fast", "palpitation", "thumping";
    - fainted: "fainted", "passed out", "nearly fainted", "almost fainted", "very dizzy";
    - suddenlyWeak: "suddenly weak", "floppy", "limp", "collapsed";
    - chestPain: "chest hurts", "chest pain", "chest ache";
    - breathing: "breathless", "short of breath", "out of breath", "hard to breathe", "breathing fast";
    - seizure: "seizure", "a fit", "jerking", "convulsion";
    - tiresQuickly: "tired", "exhausted", "no energy";
    - fever: "fever", "temperature";
    - worried: "worried".
  - **Activity.** The first match wins, in this order:
    - afterSport: "after pe", "after sport", "after football", "after running";
    - playingOrSport: "at pe", "playing", "football", "sport", "running";
    - atSchool: "at school", "in class";
    - justWokeUp: "woke up", "waking";
    - goingToSleep: "going to sleep", "bedtime", "before bed";
    - eating: "breakfast", "lunch", "dinner", "eating";
    - resting: "resting", "watching tv", "reading".
  - **Ongoing:**
    - "right now", "still", "is happening" → true;
    - "stopped", "went away", "is over", "better now" → false;
    - otherwise nil.
  - **Start time:**
    - "this morning" → 09:00 today;
    - "at 11" or "around 11:30" → that time today, or nil if it is after `now`;
    - "\(n) minutes ago", "an hour ago", "\(n) hours ago" → `now` minus that;
    - otherwise nil.
- **`apply`** sets signs, highlights, activity and `startedAt` (when given, else `now`). It sets `isOngoing` to `draft.isOngoing ?? ongoingDefault(startedAt:now:)`. It sets `isSpoken = true` and leaves `text` to the caller.

- [ ] **Step 1: Write the failing tests** in `DiaryParsingTests`. Use a fixed `now` of 21 Oct 12:00 UTC.
  - The sample voice note → signs {racingHeart}, activity `.playingOrSport`, isOngoing false, and a highlight "beeping".
  - "Ish fainted after football an hour ago" → {fainted}, `.afterSport`, startedAt 11:00.
  - "Chest hurts and short of breath right now" → {chestPain, breathing}, isOngoing true.
  - "Woke up very tired this morning" → {tiresQuickly}, `.justWokeUp`, startedAt 09:00.
  - "nothing to report" → empty signs and nil fields.
  - `FoundationModelDiaryParser.draft(from:)`, given a `Generated` with signs ["racingHeart", "blueLips"], activity "flying", and a highlight quote "not in text" → signs {racingHeart}, activity nil, no highlights.
  - `NoteSignDraft.apply` with isOngoing nil and startedAt 3 h ago → `isOngoing == false`.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.** `FoundationModelDiaryParser.parse` builds a `LanguageModelSession` with short instructions listing the sign and activity raw values. It calls `respond(to:generating: Generated.self)` and falls back to `KeywordDiaryParser` on any error. Tests never call the model.
- [ ] **Step 4: Run the full unit suite.**
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Parse spoken diary notes with the on-device model, or keywords when it isn't there"`

---

### Task 11: Speaking a diary note

**Files:**
- Create: `ECG/Diary/SpeechCapture.swift`. An `@Observable @MainActor final class SpeechCapture` using `SpeechAnalyzer` and `SpeechTranscriber`, with `AVAudioEngine` input.
- Create: `ECG/Diary/VoiceAvailability.swift`.
- Modify: `ECG/Features/Diary/NoteSignFlowView.swift`.
  - The microphone button opens a listening sheet: live transcript, Stop, then "Reading what you said…".
  - The draft pre-fills the flow, with the caption "Filled in from what you said. Check before saving."
  - A red "Get help now" banner, with "Call 119" and "Emergency help", appears at the top as soon as the draft has an emergency sign and `isOngoing != false`.
- Modify: `ECG/Features/Facilitator/FacilitatorPanel.swift` and `DemoStore`. Add `var usesSampleVoiceNote = false` and the toggle "Use a sample voice note".
- Modify: `ECG.xcodeproj/project.pbxproj` build settings for both configurations of the app target:
  - `INFOPLIST_KEY_NSMicrophoneUsageDescription = "To turn what you say into a diary note. The sound isn't kept."`;
  - `INFOPLIST_KEY_NSSpeechRecognitionUsageDescription` with the same text, if the Speech API asks for authorization.
- Test: `ECGTests/VoiceAvailabilityTests.swift`.

**Interfaces:**
- Produces:
```swift
nonisolated enum VoiceAvailability: Equatable { case available, needsDownload, unavailable
    static func decide(appLanguage: String, supportedLocales: [Locale], installedLocales: [Locale], sampleMode: Bool) -> VoiceAvailability }
```
- **Rules for `decide`:**
  - `sampleMode` → `.available`.
  - An `appLanguage` that doesn't start with "en" → `.unavailable`.
  - A supported English locale that is installed → `.available`.
  - Supported but not installed → `.needsDownload`, which shows the button and installs through `AssetInventory` on tap, with progress.
  - Otherwise → `.unavailable`, and the button is hidden.
- **`SpeechCapture`:**
  - `func start() async throws`;
  - `func stop() async -> String`, which returns the final transcript;
  - `var liveText: String`.
  - Microphone permission is denied → the sheet says "Microphone access is off. You can type instead." with a Settings link. No crash.
- **Sample mode** skips audio and returns `DiaryParsers.sampleVoiceNote` after 1 s.

- [ ] **Step 1: Write the failing tests** in `VoiceAvailabilityTests`:
  - sample mode → available;
  - "id" → unavailable;
  - en-US supported and installed → available;
  - en-US supported but not installed → needsDownload;
  - no English supported → unavailable.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.** On the Simulator, turn on the sample voice note → mic → the flow is pre-filled (Racing heart, Playing or sport, over). On a simulator with a working microphone, speak "Ish fainted right now" and check that the red banner shows at once.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests ECG.xcodeproj && git commit -m "Speak a diary note in English and fill the form from it"`

---

### Task 12: Demo diary, a recording during signs and the child's day

**Files:**
- Modify: `ECG/Model/DemoData.swift`. Add `static func diary(now:calendar:) -> [DiaryEntry]`, `usualDay`, `routines(now:)` and a during-signs recording in `history()`.
- Modify: `ECG/Model/DemoStore.swift`. `startingPoint(.demo)` loads them, and `replaceAll` saves them.
- Test: `ECGTests/RecordingFlowTests.swift` (demo history) and `ECGTests/StorePersistenceTests.swift`.

**Content.** Dates are relative to `now`, at fixed clock times, with the child named Ish:
1. **2 days ago, 11:20.** racingHeart, afterSport. Spoken: "At PE Ish said the heart was beeping and had to sit down. It stopped after a few minutes." Highlight "beeping". Ongoing true. Linked to a during-signs recording at 11:24.
   - The recording is made from `SyntheticECGSignal.vestChannels(heartRate: 170, seconds: 30)`.
   - It is analysed against the baseline like `analysed(_:)`, with context `.duringSigns`, signs {racingHeart} and `diaryEntryID` set.
2. **5 days ago, 10:40.** racingHeart, playingOrSport. Typed: "Heart racing while playing football."
3. **8 days ago, 11:05.** racingHeart, afterSport. No text.
4. **6 days ago, 07:05.** tiresQuickly, justWokeUp. Typed: "Woke up very tired, didn't want breakfast."
5. **Yesterday, 19:30.** fever, resting. Typed: "Felt warm in the evening."

**Usual day:** woke 06:30, asleep 21:00, school yes, sport no. **Override** 3 days ago: sport yes.

- [ ] **Step 1: Write the failing tests:**
  - the demo has 5 diary entries;
  - exactly one recording is `.duringSigns`, with `heartRate >= 150`, and it is linked both ways;
  - the usual day is set, with one routine;
  - everything survives `keepsData`-style reopening: use `StorePersistenceTests`' on-disk pattern.
- [ ] **Step 2: Run the tests.** Expected: failures.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.**
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Give the demo a diary, a recording during signs and a usual day"`

---

### Task 13: Measuring heart rate, RR, PR and QRS

**Files:**
- Create: `ECG/Signal/BeatIntervals.swift`.
- Test: `ECGTests/BeatIntervalsTests.swift`.

**Interfaces:**
- Produces:
```swift
nonisolated struct BeatIntervals: Equatable, Sendable {
    var lead: ECGLead
    var heartRate: Int?   // bpm
    var rr: Int?          // ms, median
    var pr: Int?          // ms, nil when no consistent P wave
    var qrs: Int?         // ms
    /// Lead II, else lead I; nil when the recording has neither.
    static func measure(_ recording: ECGRecording) -> BeatIntervals?
    static func measure(_ waveform: Waveform, lead: ECGLead) -> BeatIntervals
    /// The mean beat from -0.30 s to +0.40 s around each R peak; nil with fewer than 3 usable beats.
    static func longAverageBeat(_ samples: [Float], sampleRate: Double, rPeaks: [Int]) -> [Double]?
}
```
- **Method.** R peaks come from `BeatDetector.analyze`. RR and heart rate come from the median RR. QRS onset and offset come from the slope of the long average beat, thresholded relative to its maximum slope. P is searched for in the 300 ms before QRS onset. PR is nil when no deflection above noise is found there. Below 10 detected beats, everything is nil except `lead`. The rest of the method is the builder's call, within the tests.

- [ ] **Step 1: Write the failing tests.** The test file has its own generator at 500 Hz, 30 s, 100 bpm (RR 600 ms). Per beat, relative to QRS onset q:
  - **P:** a half-sine of 80 ms and 0.15 mV, starting at q − PR.
  - **QRS:** a piecewise-linear shape: 0 at q, −0.1 mV at q + 10 ms, +1.2 mV at q + QRS/2, −0.25 mV at q + QRS − 10 ms, 0 at q + QRS.
  - **T:** a half-sine of 160 ms and 0.3 mV, starting 120 ms after the QRS end.

  Tests:
  - PR 120 / QRS 60 and PR 160 / QRS 80 are measured within ±10 ms, with `rr` within ±5 ms of 600 and `heartRate` 100 ± 1;
  - no P wave → `pr == nil`, `qrs` still within ±10 ms;
  - Gaussian noise σ = 0.02 mV → `qrs` within ±15 ms, and `pr` within ±15 ms or nil;
  - 5 s of signal → `rr`, `pr` and `qrs` are nil;
  - an Apple Watch-style recording with only lead I → `measure(recording)?.lead == .i`;
  - a recording with only V1 → nil.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.**
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Measure heart rate, RR, PR and QRS on a long average beat"`

---

### Task 14: The doctor's recording: seven leads, intervals and the baseline overlay

**Files:**
- Create: `ECG/Features/Doctor/LeadStack.swift`, containing:
  - `LeadStack`: one horizontal `ScrollView` holding a `VStack` of rows. Each row is the lead name plus `ECGGrid` and `RecordedECG`, 80 pt high, at 100 pt/s, as in `ECGStrip`.
  - `BeatOverlayGrid`: per lead, the recording's average beat drawn over the baseline's.
- Modify: `ECG/Features/Doctor/DoctorHistoryView.swift`. `DoctorRecordingDetailView`:
  - replace the lead `Picker` with an intervals header, captioned "Measured by the app on the average beat. Check on the trace.", with "—" for nil values;
  - add a segmented control "Leads" / "Over baseline";
  - add "Parent noted", with sign and activity chips and the linked diary text;
  - for watch recordings, show "Six limb leads need a vest recording."
- Test: `ECGTests/LeadStackTests.swift`.

**Interfaces:**
- Produces: `extension ECGRecording { var stackedLeads: [ECGLead] }`. It returns `[.i, .ii, .iii, .aVR, .aVL, .aVF]` filtered by `availableLeads`, plus `.v1` if stored.
- Consumes: `BeatIntervals.measure` (Task 13), `ECGRecording.channel(_:)`, `BeatDetector` averages for the overlay, and `DemoStore.recording(for:)` for the baseline (`store.baseline.recording`).

- [ ] **Step 1: Write the failing tests:**
  - `stackedLeads` for a vest recording (I, II, V1 stored) is `[.i, .ii, .iii, .aVR, .aVL, .aVF, .v1]`;
  - for a watch recording (I only) it is `[.i]`;
  - for I and V1 stored it is `[.i, .v1]`.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.** Measure intervals off the main actor, the way the detail view already loads signals.
- [ ] **Step 4: Run the full unit suite.** On the Simulator, open doctor access (PIN 1234) → a recording. Check the seven strips scroll together. Open the during-signs recording: heart rate ≈ 170 and "Parent noted" with the text.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Show the doctor every lead with intervals and the beat over the baseline"`

---

### Task 15: The doctor's home and diary

**Files:**
- Create: `ECG/Model/VisitSummary.swift`, containing `VisitSummary` and `SignCount`.
- Modify: `ECG/Features/Doctor/DoctorAccessView.swift`. `DoctorScreen` shows:
  - a summary card ("Since last visit · \(lastVisit)") with four stats and per-day bars (done/expected, amber when the day has signs);
  - the rows from spec §5.1: Recordings, Diary, Recording plan, Baseline, Next visit, Start a new visit, Child's details, Change clinic PIN;
  - the existing CSV export;
  - "Exit doctor mode".
- Create: `ECG/Features/Doctor/DoctorDiaryView.swift`:
  - per-sign counts at the top, then the usual day once;
  - a sign filter in the toolbar;
  - entries newest first, grouped by day with that day's override, using `DiaryEntryCard` (Task 9), read-only;
  - plain "Signs on <date>" cards for recordings with ticked signs and no linked entry.
- Test: `ECGTests/VisitSummaryTests.swift`.

**Interfaces:**
- Produces:
```swift
nonisolated struct SignCount: Equatable { var sign: Symptom; var times: Int; var topActivity: DiaryActivity?; var topActivityCount: Int; var topBlockStartHour: Int? }  // 2-hour blocks at even hours
nonisolated struct VisitSummary: Equatable {
    var checksDone: Int; var checksExpected: Int; var changes: Int; var signs: Int; var duringSigns: Int
    var days: [(day: Date, done: Int, expected: Int, hasSigns: Bool)]   // compare fields in tests, not the tuple array
    static func make(since lastVisit: Date, through now: Date, plans: PlanHistory, reminderTimes: [Date], recordings: [RecordingEntry], diary: [DiaryEntry], calendar: Calendar = .current) -> VisitSummary
    static func signCounts(since lastVisit: Date, recordings: [RecordingEntry], diary: [DiaryEntry], calendar: Calendar = .current) -> [SignCount]   // sorted by times desc, then table order
}
```
  Since `days` holds tuples, write `Equatable` by hand or drop the conformance. A recording's ticked signs count only when `diaryEntryID == nil`. `changes` counts recordings since `lastVisit` whose status isn't `.noChange`.

- [ ] **Step 1: Write the failing tests:**
  - the counts for a fixed dataset of three days: 2 at-rest checks a day, one unsure, one diary entry linked to a during-signs recording with {racingHeart}, and one scheduled recording with {fever} and no entry → done 5, expected 6, changes 1, signs 2, duringSigns 1;
  - a linked recording with the same sign doesn't add to `racingHeart.times`;
  - `signCounts`: three racingHeart entries at 10:40, 11:05 and 11:20, two `.afterSport` → times 3, topActivity `.afterSport` with count 2, topBlockStartHour 10.
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.** On the Simulator, check the doctor's home with the demo, the Diary filtered by Racing heart, and "Start a new visit".
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Give the doctor a since-last-visit summary and the diary"`

---

### Task 16: The PDF report

**Files:**
- Create: `ECG/Features/Doctor/VisitReportPDF.swift`, containing `PDFScale`, `ReportPage` and `VisitReportPDF`.
- Modify: `ECG/Features/Doctor/DoctorAccessView.swift`. Add "Export PDF since last visit".
- Modify: `ECG/Features/Doctor/DoctorHistoryView.swift`. Export becomes a `Menu` with "CSV" (existing) and "PDF".
- Both use the existing `ShareSheet` and `exportPresentation` (`RecordingExporter.swift`).
- Test: `ECGTests/VisitReportPDFTests.swift`.

**Interfaces:**
- Produces:
```swift
nonisolated enum PDFScale {
    static let pointsPerMillimetre: CGFloat = 72 / 25.4
    static func width(seconds: Double) -> CGFloat        // 25 mm/s
    static func height(millivolts: Double) -> CGFloat    // 10 mm/mV
}
nonisolated enum ReportPage: Equatable { case summary, diary, ecg(UUID?) }   // nil = baseline
enum VisitReportPDF {
    static func pages(recordings: [RecordingEntry], includeBaseline: Bool) -> [ReportPage]   // summary, diary, baseline, then each recording with status != .noChange or context == .duringSigns, oldest first
    static func render(store: DemoStore, since lastVisit: Date, now: Date) async -> Data
    static func render(recording: RecordingEntry, store: DemoStore) async -> Data           // baseline page + that recording's page
    static func fileName(childName: String, from: Date, to: Date) -> String               // "Ish ECG 13 Oct – 27 Oct.pdf"
}
```
- **Paper.** Summary and diary pages are A4 portrait (595.2 × 841.8 pt). ECG pages are A4 landscape.
- **ECG pages:**
  - the first 10 s of each lead in `stackedLeads`, at true scale, with a 1 mV calibration pulse and a 1 mm / 5 mm grid;
  - a header with the date, context, status and the `BeatIntervals` numbers ("—" for nil);
  - the waveforms are drawn with `CGContext` paths, not SwiftUI.
- **Watch and short recordings** still render, with whatever leads exist.

- [ ] **Step 1: Write the failing tests:**
  - `PDFScale.width(seconds: 1)` is 70.866 ± 0.01 and `height(millivolts: 1)` is 28.346 ± 0.01;
  - `pages(…)` for 3 recordings (noChange, unsure, duringSigns) with the baseline → `[.summary, .diary, .ecg(nil), .ecg(unsureID), .ecg(duringID)]`;
  - `PDFDocument(data: render(store: demoStore, …))!.pageCount` equals `pages(…).count` for the demo;
  - a watch-only recording renders 2 pages through `render(recording:store:)`;
  - `fileName` for 13 Oct and 27 Oct 2026 is "Ish ECG 13 Oct – 27 Oct.pdf".
- [ ] **Step 2: Run the tests.** Expected: build failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full unit suite.** On the Simulator, export the PDF since the last visit and open it in the share sheet preview. Check the grid is true scale: a 1 mV pulse is 2 big squares high.
- [ ] **Step 5: Commit.** `git add -A ECG ECGTests && git commit -m "Export a PDF report of everything since the last visit"`
