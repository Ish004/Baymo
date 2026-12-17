//
//  ECGTests.swift
//  ECGTests
//
//  Created by Danil Masnaviev on 15.10.2026.
//

import Foundation
import Testing
import UserNotifications
@testable import ECG

struct BeatDetectorTests {
    @Test(arguments: [70.0, 100.0, 130.0, 180.0])
    func findsTheHeartRateOfACleanSignal(heartRate: Double) throws {
        let samples = SyntheticECGSignal.samples(heartRate: heartRate, seconds: 30, sampleRate: 512, noise: 0.02)
        let analysis = BeatDetector.analyze(samples, sampleRate: 512)
        let detected = try #require(analysis.heartRate)
        #expect(abs(detected - heartRate) < 4)
        #expect(try #require(analysis.shapeConsistency) > 0.9)
        #expect(try #require(analysis.rhythmVariability) < 0.08)
    }

    @Test func findsBeatsWhenTheSignalIsUpsideDown() throws {
        let samples = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 512).map { -$0 }
        let analysis = BeatDetector.analyze(samples, sampleRate: 512)
        #expect(abs(try #require(analysis.heartRate) - 100) < 4)
    }

    @Test func irregularRhythmHasHighVariability() throws {
        let samples = SyntheticECGSignal.samples(heartRate: 150, seconds: 30, sampleRate: 512, irregular: true, noise: 0.01)
        let analysis = BeatDetector.analyze(samples, sampleRate: 512)
        #expect(try #require(analysis.rhythmVariability) > 0.15)
        #expect(try #require(analysis.shapeConsistency) > 0.8)
    }

    @Test func noiseDoesNotLookLikeAHeartbeat() {
        let samples = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 512, noise: 0.4, heartbeat: false)
        let analysis = BeatDetector.analyze(samples, sampleRate: 512)
        #expect((analysis.shapeConsistency ?? 0) < RecordingQualityCheck.minimumShapeConsistency)
    }

    @Test func flatSignalHasNoBeats() {
        let analysis = BeatDetector.analyze([Float](repeating: 0, count: 512 * 30), sampleRate: 512)
        #expect(analysis.beatCount == 0)
        #expect(analysis.heartRate == nil)
    }
}

@MainActor
struct RecordingDueTests {
    private func today(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now)!
    }

    private func store() -> DemoStore {
        let store = DemoStore()
        store.adoptPlan(RecordingPlan(
            effectiveFrom: .now,
            until: Calendar.current.date(byAdding: .day, value: 14, to: today(0, 0))!,
            days: .everyDay,
            perDay: 1,
            timing: .setTimes([today(18, 0)]),
            durationMinutes: 5,
            position: .lyingOnBack
        ))
        store.replaceHistory([])
        return store
    }

    @Test func dueFromHalfAnHourBeforeUntilAnHourAfter() {
        let store = store()
        #expect(store.isRecordingDue(at: today(17, 29)) == false)
        #expect(store.isRecordingDue(at: today(17, 31)) == true)
        #expect(store.isRecordingDue(at: today(18, 59)) == true)
        #expect(store.isRecordingDue(at: today(19, 1)) == false)
    }

    @Test func notDueOnceARecordingIsDone() {
        let store = store()
        store.replaceHistory([(entry: DemoData.entry(status: .noChange, date: today(17, 40), duration: 300, baselineHeartRate: 104), recording: nil)])
        #expect(store.isRecordingDue(at: today(18, 10)) == false)
    }

    @Test func notDueWhileSnoozed() {
        let store = store()
        store.snoozedUntil = today(18, 15)
        #expect(store.isRecordingDue(at: today(18, 5)) == false)
        #expect(store.isRecordingDue(at: today(18, 16)) == true)
    }
}

struct SymptomTests {
    @Test func signsExcludeWorried() {
        #expect(!Symptom.signs.contains(.worried))
    }
}

@MainActor
struct DoctorPINTests {
    @Test func correctPINUnlocksAndResetsAttempts() {
        let store = DemoStore()
        #expect(store.verifyPIN("0000") == .wrong(attemptsLeft: 4))
        #expect(store.verifyPIN("1234") == .correct)
        #expect(store.failedPINAttempts == 0)
    }

    @Test func fiveWrongTriesLockForAMinute() {
        let store = DemoStore()
        let now = Date(timeIntervalSince1970: 1_000_000)
        for _ in 0..<4 {
            _ = store.verifyPIN("0000", at: now)
        }
        #expect(store.verifyPIN("0000", at: now) == .locked(until: now.addingTimeInterval(60)))
        #expect(store.verifyPIN("1234", at: now.addingTimeInterval(30)) == .locked(until: now.addingTimeInterval(60)))
        #expect(store.verifyPIN("1234", at: now.addingTimeInterval(61)) == .correct)
    }
}

@MainActor
struct GuideCounterTests {
    @Test func firstThreeRecordingsWithEachDeviceAreGuided() {
        let store = DemoStore(start: .firstVisit)
        store.analyzer = RuleBasedAnalyzer()
        #expect(store.needsGuide(for: .vest))
        for _ in 0..<3 {
            store.save(DemoData.entry(status: .noChange, date: .now, duration: 300, baselineHeartRate: 104), recording: nil)
        }
        #expect(!store.needsGuide(for: .vest))
        #expect(store.needsGuide(for: .appleWatch))
    }

    @Test func demoChildSkipsTheVestGuide() {
        let store = DemoStore(start: .demo)
        #expect(!store.needsGuide(for: .vest))
        #expect(store.hasCompletedSetup)
    }

    @Test func firstVisitStartsEmpty() {
        let store = DemoStore(start: .firstVisit)
        #expect(!store.hasCompletedSetup)
        #expect(store.recordings.isEmpty)
        #expect(store.child.name.isEmpty)
    }
}

struct HistoryCalendarTests {
    @Test func pagingKeepsCalendarBoundariesAcrossYearsAndShortMonths() {
        let december = HistoryPeriod.month.start(of: date(2026, 12, 31), calendar: calendar)
        let january = HistoryPeriod.month.adding(1, to: december, calendar: calendar)
        #expect(calendar.component(.year, from: january) == 2027)
        #expect(calendar.component(.month, from: january) == 1)
        #expect(calendar.component(.day, from: january) == 1)
        let february = HistoryPeriod.month.adding(1, to: january, calendar: calendar)
        #expect(calendar.component(.day, from: february) == 1)
        let monday = HistoryPeriod.week.start(of: date(2027, 1, 1), calendar: calendar)
        #expect(calendar.component(.weekday, from: monday) == 2)
        #expect(calendar.component(.day, from: monday) == 28)
        let pages = HistoryPeriod.week.pages(around: monday, calendar: calendar)
        #expect(Set(pages).count == pages.count)
        #expect(pages == pages.sorted())
        #expect(pages[24] == monday)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func gridStartsUnderTheRightWeekday() {
        // 1 October 2026 is a Thursday; with Monday first, three blanks come before it.
        let grid = HistoryCalendar.grid(for: date(2026, 10, 15), calendar: calendar)
        #expect(grid.prefix(3).allSatisfy { $0 == nil })
        #expect(grid[3].map { calendar.component(.day, from: $0) } == 1)
        #expect(grid.compactMap { $0 }.count == 31)
    }

    @Test func dayShowsItsMostSeriousResult() {
        let recordings = [
            DemoData.entry(status: .noChange, date: date(2026, 10, 14, 8), duration: 300, baselineHeartRate: 104),
            DemoData.entry(status: .unsure, date: date(2026, 10, 14, 18), duration: 300, baselineHeartRate: 104),
            DemoData.entry(status: .noChange, date: date(2026, 10, 13), duration: 300, baselineHeartRate: 104),
        ]
        #expect(HistoryCalendar.worstStatus(on: date(2026, 10, 14), in: recordings, calendar: calendar) == .unsure)
        #expect(HistoryCalendar.worstStatus(on: date(2026, 10, 13), in: recordings, calendar: calendar) == .noChange)
        #expect(HistoryCalendar.worstStatus(on: date(2026, 10, 12), in: recordings, calendar: calendar) == nil)
    }
}

struct ReminderTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 2026-10-21 is a Wednesday.
    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private var reminderTimes: [Date] { [date(1, 7), date(1, 16)] }

    private func plan(
        _ days: PlanDays = .everyDay, perDay: Int = 2, timing: PlanTiming = .atRest, from: Date? = nil, until: Date? = nil
    ) -> RecordingPlan {
        RecordingPlan(
            effectiveFrom: from ?? date(1), until: until ?? date(30, month: 11), days: days, perDay: perDay, timing: timing,
            durationMinutes: 5, position: .lyingOnBack
        )
    }

    private func entry(_ date: Date) -> RecordingEntry {
        RecordingEntry(
            date: date, duration: 300, status: .noChange, heartRate: 100, reasons: [], notes: "", symptoms: [], device: .vest,
            context: .scheduled
        )
    }

    private func planned(
        _ plan: RecordingPlan, now: Date, times: [Date]? = nil, recordings: [RecordingEntry] = [], days: Int = 14
    ) -> [PlannedReminder] {
        ReminderScheduler.plannedReminders(
            from: now, days: days, plans: PlanHistory([plan]), reminderTimes: times ?? reminderTimes, recordings: recordings, calendar: calendar
        )
    }

    @Test func remindersSkipDoneChecksAndThePast() {
        let result = planned(plan(), now: date(21, 9), recordings: [entry(date(21, 7, 30))])
        #expect(result.prefix(3).map(\.date) == [date(21, 16), date(22, 7), date(22, 16)])
        #expect(result.count == 27)
        #expect(result.first?.id == "plan-20261021-1")
    }

    @Test func onlyRecordingDaysGetReminders() {
        let result = planned(plan(.weekdays([2, 4, 6])), now: date(21, 9))
        #expect(!result.isEmpty)
        #expect(result.allSatisfy { [2, 4, 6].contains(calendar.component(.weekday, from: $0.date)) })
    }

    @Test func aFullBlockStopsReminders() {
        let result = planned(
            plan(.timesPerWeek(2), perDay: 1, from: date(19)), now: date(20, 18),
            recordings: [entry(date(19, 8)), entry(date(20, 8))]
        )
        #expect(result.first?.date == date(26, 7))
        #expect(result.allSatisfy { $0.date >= date(26) })
    }

    @Test func aFullMonthBlockStopsRemindersUntilTheNext() {
        let result = planned(
            plan(.timesPerMonth(2), perDay: 1, from: date(13), until: date(31 + 30)), now: date(21, 9),
            recordings: [entry(date(14, 8)), entry(date(20, 8))], days: 30
        )
        #expect(result.first?.date == date(31 + 13, 7))
        #expect(result.allSatisfy { $0.date >= date(31 + 13) })
    }

    @Test func aMonthBlockRemindsDailyUntilItIsFull() {
        let result = planned(
            plan(.timesPerMonth(2), perDay: 1, from: date(13), until: date(31 + 30)), now: date(21, 9),
            recordings: [entry(date(14, 8))]
        )
        #expect(result.first?.date == date(22, 7))
    }

    @Test func aBlockDayKeepsItsReminderAfterARecordingToday() {
        let result = planned(
            plan(.timesPerWeek(3), perDay: 1, from: date(19)), now: date(20, 6),
            recordings: [entry(date(20, 5))]
        )
        #expect(result.first?.date == date(20, 7))
    }

    @Test func remindersStopAtUntil() {
        let result = planned(plan(until: date(23)), now: date(21, 9))
        #expect(result.last?.date == date(23, 16))
        #expect(result.allSatisfy { $0.date < date(24) })
    }

    @Test func setTimesUseTheDoctorsTimes() {
        let result = planned(plan(timing: .setTimes([date(1, 8), date(1, 18)])), now: date(21, 5))
        #expect(result.prefix(2).map(\.date) == [date(21, 8), date(21, 18)])
        #expect(result.allSatisfy { [8, 18].contains(calendar.component(.hour, from: $0.date)) })
    }

    @Test func anEveningCheckDoneEarlyNeedsNoEveningReminder() {
        // Recorded at 17:15, inside the 18:00 window: the evening check is done, so 18:00 gets no reminder.
        let result = planned(
            plan(timing: .setTimes([date(1, 8), date(1, 18)])), now: date(21, 17, 30), recordings: [entry(date(21, 17, 15))]
        )
        #expect(!result.contains { $0.date == date(21, 18) })
        #expect(result.first?.date == date(22, 8))
    }

    @Test func setTimesEnteredOutOfOrderStillRemindForTheEvening() {
        let result = planned(
            plan(timing: .setTimes([date(1, 18), date(1, 8)])), now: date(21, 9), recordings: [entry(date(21, 8))]
        )
        #expect(result.first?.date == date(21, 18))
        #expect(result.first?.id == "plan-20261021-1")
    }

    @Test func neverMoreThan64() {
        let times = [date(1, 7), date(1, 12), date(1, 16)]
        let result = planned(plan(perDay: 3), now: date(21, 5), times: times)
        #expect(result.count <= 42)
        #expect(result.count == 42)
    }

    @Test func todaysSecondReminderKeepsItsTimeAfterTheFirstCheck() {
        // Recorded at 15:00, the second check still has its own 16:00 reminder.
        let result = planned(plan(), now: date(21, 15, 30), recordings: [entry(date(21, 15))])
        #expect(result.first?.date == date(21, 16))
    }

    @Test func aCheckDoneLateDoesNotTakeTheNextRemindersAway() {
        // Recorded at 22:00 as check 1: check 2 keeps its 16:00 reminder on the next day only, nothing is left today.
        let result = planned(plan(), now: date(21, 22, 30), recordings: [entry(date(21, 22))])
        #expect(result.first?.date == date(22, 7))
    }
}

struct CoreMLWindowCheckTests {
    /// Same window scored by the PyTorch checkpoint. Core ML matched it within 0.000002.
    private static let pytorchLogits: [Float] = [
        -0.7522395849227905, -3.66093373298645, -3.686638355255127,
        3.1458425521850586, -2.945138454437256, 1.8783074617385864
    ]

    @Test func oneWindowMatchesTheCheckpoint() throws {
        let analyzer = try CoreMLSavedECGAnalyzer()
        let logits = try analyzer.logits(forPreparedWindow: checkWindow())
        #expect(logits.count == Self.pytorchLogits.count)
        for (got, expected) in zip(logits, Self.pytorchLogits) {
            #expect(abs(got - expected) < 0.0001)
        }
    }

    @Test func aThirtySecondVestSignalGetsAComparison() async throws {
        let analyzer = try CoreMLSavedECGAnalyzer()
        let today = vestRecording(heartRate: 140)
        let usual = vestRecording(heartRate: 80)
        let output = try await analyzer.analyze(ECGAnalysisInput(
            patientID: UUID(),
            recordingID: today.id,
            recording: today,
            baseline: PatientBaselineVersion(
                id: UUID(), patientID: UUID(), version: 1, createdAt: .now,
                title: "Check", sourceRecordingID: nil, sourceDescription: "Simulator check",
                recording: usual)))
        #expect(output.comparison != .notAssessable)
    }

    /// Vest rate: 250 samples per second, leads I, II, and V1, long enough for the first minute.
    private func vestRecording(heartRate: Double) -> ECGRecording {
        ECGRecording(
            device: .vest,
            deviceModel: "Simulator vest",
            startDate: Date(timeIntervalSince1970: 1_000_000),
            channels: SyntheticECGSignal.vestChannels(heartRate: heartRate, seconds: 60, sampleRate: 250),
            origin: .simulated
        )
    }

    /// Lead I ramps across the window, lead II repeats a short ramp, lead III steps at 5 seconds.
    private func checkWindow() -> [[Float]] {
        (0..<3).map { lead in
            (0..<2500).map { index in
                let n = Float(index)
                switch lead {
                case 0: return (n - 1250) / 1250
                case 1: return (n.truncatingRemainder(dividingBy: 250) - 125) / 125
                default: return index < 1250 ? 0.2 : -0.2
                }
            }
        }
    }
}

@MainActor
struct ReminderActionTests {
    @Test func snoozeFromTheNotificationSnoozesWithoutOpening() {
        let delegate = AppDelegate()
        delegate.store.reset(to: .demo)
        delegate.store.preferences.remindersEnabled = true
        delegate.handleReminder(action: ReminderScheduler.snoozeActionID)
        #expect(delegate.store.isSnoozed)
        #expect(!delegate.store.pendingRecordingStart)
    }

    @Test func startNowOpensTheRecordingFlow() {
        let delegate = AppDelegate()
        delegate.store.reset(to: .demo)
        delegate.store.preferences.remindersEnabled = true
        delegate.handleReminder(action: ReminderScheduler.startActionID)
        #expect(delegate.store.pendingRecordingStart)
    }

    @Test func remindersDoNothingBeforeSetUp() {
        let delegate = AppDelegate()
        delegate.store.reset(to: .firstVisit)
        delegate.handleReminder(action: ReminderScheduler.startActionID)
        #expect(!delegate.store.pendingRecordingStart)
    }

    @Test func tappingACheckWarningReturnsToTheCheckWithoutStartingAnother() {
        let delegate = AppDelegate()
        delegate.store.reset(to: .demo)
        delegate.store.preferences.remindersEnabled = true
        delegate.handleReminder(action: UNNotificationDefaultActionIdentifier, requestID: SessionAlertNotifier.requestID)
        #expect(!delegate.store.pendingRecordingStart)
    }
}
