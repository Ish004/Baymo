import Foundation
import Testing
@testable import ECG

struct PlanChecksTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 2026-10-21 is a Wednesday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    private var reminders: [Date] { [date(1, 7), date(1, 16)] }

    private func plan(_ days: PlanDays, perDay: Int, timing: PlanTiming = .atRest, from: Date, until: Date) -> RecordingPlan {
        RecordingPlan(
            effectiveFrom: from,
            until: until,
            days: days,
            perDay: perDay,
            timing: timing,
            durationMinutes: 5,
            position: .lyingOnBack
        )
    }

    private func entry(_ date: Date, _ status: RecordingStatus = .noChange, context: RecordingContext = .scheduled) -> RecordingEntry {
        RecordingEntry(
            date: date, duration: 300, status: status, heartRate: 100, reasons: [], notes: "", symptoms: [], device: .vest,
            context: context
        )
    }

    private func day(_ day: Date, _ plans: PlanHistory, _ recordings: [RecordingEntry], now: Date) -> PlanDay {
        PlanChecks.day(day, plans: plans, reminderTimes: reminders, recordings: recordings, now: now, calendar: calendar)
    }

    private func isExtra(_ entry: RecordingEntry, _ plans: PlanHistory, _ recordings: [RecordingEntry]) -> Bool {
        PlanChecks.isExtra(entry, plans: plans, reminderTimes: reminders, recordings: recordings, calendar: calendar)
    }

    private func isDue(at now: Date, _ plans: PlanHistory, _ recordings: [RecordingEntry]) -> Bool {
        PlanChecks.isDue(at: now, plans: plans, reminderTimes: reminders, recordings: recordings, calendar: calendar)
    }

    private var everyDayTwice: PlanHistory {
        PlanHistory([plan(.everyDay, perDay: 2, from: date(12, 0), until: date(31, 0))])
    }

    @Test func everyDayTwiceCountsTwoChecksAndTheRestAreExtras() {
        let first = entry(date(21, 7, 10))
        let second = entry(date(21, 8), .unsure)
        let extra = entry(date(21, 15, 30))
        let recordings = [extra, second, first]
        let result = day(date(21, 0), everyDayTwice, recordings, now: date(21, 20))
        #expect(result.expected == 2)
        #expect(result.checks.map(\.state) == [
            .done(changed: false, entryID: first.id),
            .done(changed: true, entryID: second.id),
        ])
        #expect(result.checks.map(\.time) == [date(21, 7, 10), date(21, 8)])
        #expect(result.checks.map(\.checkNumber) == [1, 2])
        #expect(result.extras.map(\.time) == [date(21, 15, 30)])
        #expect(result.extras.map(\.state) == [.done(changed: false, entryID: extra.id)])
        #expect(result.extras.allSatisfy { $0.isExtra })
        #expect(isExtra(extra, everyDayTwice, recordings))
        #expect(!isExtra(first, everyDayTwice, recordings))
        #expect(!isExtra(second, everyDayTwice, recordings))
    }

    @Test func everyRecordingCountsInTimeOrderUntilTheDaysNumberIsReached() {
        let first = entry(date(21, 7))
        let again = entry(date(21, 8))
        let result = day(date(21, 0), everyDayTwice, [first, again], now: date(21, 9))
        #expect(result.checks.map(\.checkNumber) == [1, 2])
        #expect(result.checks.map(\.state) == [
            .done(changed: false, entryID: first.id),
            .done(changed: false, entryID: again.id),
        ])
        #expect(result.extras.isEmpty)

        // Only the recording after the day's number is an extra.
        let third = entry(date(21, 10))
        let later = day(date(21, 0), everyDayTwice, [first, again, third], now: date(21, 11))
        #expect(later.checks.map(\.state) == [
            .done(changed: false, entryID: first.id),
            .done(changed: false, entryID: again.id),
        ])
        #expect(later.extras.map(\.time) == [date(21, 10)])
    }

    @Test func missedOnceTheDayIsOver() {
        let morning = entry(date(20, 7))
        let past = day(date(20, 0), everyDayTwice, [morning], now: date(21, 9))
        #expect(past.checks.map(\.checkNumber) == [1, 2])
        #expect(past.checks[0].state == .done(changed: false, entryID: morning.id))
        #expect(past.checks[1].state == .missed)
        #expect(past.checks[1].time == date(20, 16))
        // The day is over at the next day's start, not before.
        #expect(day(date(20, 0), everyDayTwice, [morning], now: date(20, 23, 59)).checks[1].state == .next)
        #expect(day(date(20, 0), everyDayTwice, [morning], now: date(21, 0)).checks[1].state == .missed)
        // Tomorrow's checks are upcoming.
        #expect(day(date(22, 0), everyDayTwice, [], now: date(21, 9)).checks.map(\.state) == [.upcoming, .upcoming])
    }

    @Test func everyOtherDayCountsFromTheVersionStart() {
        let version = plan(.everyOtherDay, perDay: 1, from: date(19, 0), until: date(31, 0))
        for day in [19, 21, 23] {
            #expect(version.expectsChecks(on: date(day, 12), calendar: calendar), "\(day) Oct")
        }
        for day in [20, 22] {
            #expect(!version.expectsChecks(on: date(day, 12), calendar: calendar), "\(day) Oct")
        }
    }

    /// Clocks go back on 25 Oct 2026 and forward on 29 Mar 2026 in Berlin, so days aren't 24 hours long.
    @Test func everyOtherDayAcrossDST() {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func local(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            berlin.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
        }

        let october = plan(.everyOtherDay, perDay: 1, from: local(10, 24, 0), until: local(11, 30, 0))
        for time in [local(10, 24, 0, 30), local(10, 24, 23, 30), local(10, 26, 0, 30), local(10, 26, 23, 30)] {
            #expect(october.expectsChecks(on: time, calendar: berlin), "\(time)")
        }
        for time in [local(10, 25, 0, 30), local(10, 25, 23, 30)] {
            #expect(!october.expectsChecks(on: time, calendar: berlin), "\(time)")
        }

        let march = plan(.everyOtherDay, perDay: 1, from: local(3, 28, 0), until: local(4, 30, 0))
        #expect(march.expectsChecks(on: local(3, 28, 12), calendar: berlin))
        #expect(!march.expectsChecks(on: local(3, 29, 12), calendar: berlin))
        #expect(march.expectsChecks(on: local(3, 30, 0, 30), calendar: berlin))

        // A recording at 23:58 belongs to its own day.
        let late = entry(local(10, 26, 23, 58))
        let plans = PlanHistory([october])
        let lateDay = PlanChecks.day(local(10, 26, 12), plans: plans, reminderTimes: [], recordings: [late], now: local(10, 28, 9), calendar: berlin)
        #expect(lateDay.checks.map(\.state) == [.done(changed: false, entryID: late.id)])
        let nextDay = PlanChecks.day(local(10, 27, 12), plans: plans, reminderTimes: [], recordings: [late], now: local(10, 28, 9), calendar: berlin)
        #expect(nextDay.extras.isEmpty)
        #expect(nextDay.checks.isEmpty)
    }

    @Test func weekdaysOnly() {
        let plans = PlanHistory([plan(.weekdays([2, 4, 6]), perDay: 2, from: date(19, 0), until: date(31, 0))])
        let thursdayRecording = entry(date(22, 10))
        #expect(day(date(21, 0), plans, [], now: date(21, 9)).expected == 2)
        let thursday = day(date(22, 0), plans, [thursdayRecording], now: date(22, 12))
        #expect(thursday.expected == 0)
        #expect(thursday.checks.isEmpty)
        #expect(thursday.extras.map(\.state) == [.done(changed: false, entryID: thursdayRecording.id)])
        #expect(isExtra(thursdayRecording, plans, [thursdayRecording]))
        // After Wednesday comes Friday.
        #expect(PlanChecks.nextRecordingDay(after: date(21, 10), plans: plans, calendar: calendar) == date(23, 0))
    }

    @Test func timesPerWeekBlocksStartAtTheVersion() {
        // 24 Oct is a Saturday: blocks run Saturday to Friday, not Monday to Sunday.
        let plans = PlanHistory([plan(.timesPerWeek(3), perDay: 1, from: date(24, 0), until: date(31, 0))])
        let saturday = entry(date(24, 8))
        let sunday = entry(date(25, 9))
        let monday = entry(date(26, 9))
        let tuesday = entry(date(27, 9))
        let recordings = [tuesday, monday, sunday, saturday]

        let block = PlanChecks.block(containing: date(25, 12), plans: plans, recordings: recordings, now: date(27, 12), calendar: calendar)
        #expect(block == PlanBlock(start: date(24, 0), end: date(30, 0), expected: 3, done: 3))

        let first = day(date(24, 0), plans, recordings, now: date(27, 12))
        #expect(first.expected == 0)
        #expect(first.checks.map(\.state) == [.done(changed: false, entryID: saturday.id)])
        #expect(first.checks.map(\.checkNumber) == [1])
        #expect(first.extras.isEmpty)
        #expect(day(date(26, 0), plans, recordings, now: date(27, 12)).checks.map(\.checkNumber) == [3])

        // The block is full, so Tuesday's recording is an extra.
        let full = day(date(27, 0), plans, recordings, now: date(27, 12))
        #expect(full.checks.isEmpty)
        #expect(full.extras.map(\.state) == [.done(changed: false, entryID: tuesday.id)])
        #expect(isExtra(tuesday, plans, recordings))

        // A block expects its whole number, even when the range covers only part of it.
        let tally = PlanChecks.tally(
            from: date(24, 0), through: date(26, 0), plans: plans, reminderTimes: reminders, recordings: recordings,
            now: date(27, 12), calendar: calendar
        )
        #expect(tally.done == 3)
        #expect(tally.expected == 3)
    }

    @Test func aBlockCountsEveryRecordingInTimeOrderEvenOnOneDay() {
        let plans = PlanHistory([plan(.timesPerWeek(3), perDay: 1, from: date(24, 0), until: date(31, 0))])
        let recordings = [entry(date(25, 8)), entry(date(25, 8, 5)), entry(date(25, 9))]
        let block = PlanChecks.block(containing: date(25, 12), plans: plans, recordings: recordings, now: date(25, 12), calendar: calendar)
        #expect(block == PlanBlock(start: date(24, 0), end: date(30, 0), expected: 3, done: 3))
        let result = day(date(25, 0), plans, recordings, now: date(25, 12))
        #expect(result.checks.map(\.checkNumber) == [1, 2, 3])
        #expect(result.extras.isEmpty)
    }

    @Test func aShortBlockExpectsFewer() {
        let cutByUntil = PlanHistory([plan(.timesPerWeek(3), perDay: 1, from: date(24, 0), until: date(26, 0))])
        let block = PlanChecks.block(containing: date(25, 12), plans: cutByUntil, recordings: [], now: date(25, 12), calendar: calendar)
        #expect(block == PlanBlock(start: date(24, 0), end: date(26, 0), expected: 2, done: 0))

        // A new version from 27 Oct cuts the block short too.
        var cutByVersion = PlanHistory([plan(.timesPerWeek(3), perDay: 1, from: date(24, 0), until: date(31, 0))])
        cutByVersion.adopt(plan(.everyDay, perDay: 1, from: date(27, 0), until: date(31, 0)), calendar: calendar)
        let shortened = PlanChecks.block(containing: date(24, 12), plans: cutByVersion, recordings: [], now: date(27, 12), calendar: calendar)
        #expect(shortened == PlanBlock(start: date(24, 0), end: date(26, 0), expected: 2, done: 0))
        #expect(PlanChecks.block(containing: date(27, 12), plans: cutByVersion, recordings: [], now: date(27, 12), calendar: calendar) == nil)

        // Cut short by its own `until`, the block counts only its smaller number.
        let three = [entry(date(24, 9)), entry(date(25, 9)), entry(date(26, 9))]
        let counted = PlanChecks.block(containing: date(26, 12), plans: cutByUntil, recordings: three, now: date(27, 9), calendar: calendar)
        #expect(counted == PlanBlock(start: date(24, 0), end: date(26, 0), expected: 2, done: 2))
        #expect(day(date(26, 0), cutByUntil, three, now: date(27, 9)).extras.map(\.time) == [date(26, 9)])
    }

    /// A new version cuts the block short, but the checks already counted in it stay checks.
    @Test func aNewVersionKeepsABlocksPastChecks() {
        let recordings = [entry(date(24, 9)), entry(date(25, 9)), entry(date(26, 9))]
        var plans = PlanHistory([plan(.timesPerWeek(3), perDay: 1, from: date(24, 0), until: date(31, 0))])
        func block() -> PlanBlock? {
            PlanChecks.block(containing: date(26, 0), plans: plans, recordings: recordings, now: date(27, 9), calendar: calendar)
        }

        let before = day(date(26, 0), plans, recordings, now: date(27, 9))
        #expect(before.checks.map(\.checkNumber) == [3])
        #expect(block() == PlanBlock(start: date(24, 0), end: date(30, 0), expected: 3, done: 3))

        plans.adopt(plan(.everyDay, perDay: 1, from: date(27, 0), until: date(31, 0)), calendar: calendar)
        let after = day(date(26, 0), plans, recordings, now: date(27, 9))
        #expect(after.checks.map(\.checkNumber) == [3])
        #expect(after.extras.isEmpty)
        #expect(block() == PlanBlock(start: date(24, 0), end: date(26, 0), expected: 3, done: 3))
    }

    /// `date(31 + n)` is `n` November.
    @Test func timesPerMonthBlocksRunFromTheStartDayToTheDayBeforeNextMonth() {
        let plans = PlanHistory([plan(.timesPerMonth(2), perDay: 1, from: date(13, 0), until: date(31 + 30, 0))])
        let first = entry(date(14, 8))
        let second = entry(date(20, 8))
        let third = entry(date(22, 8))
        let recordings = [third, second, first]
        let block = PlanChecks.block(containing: date(25, 12), plans: plans, recordings: recordings, now: date(31 + 1, 12), calendar: calendar)
        #expect(block == PlanBlock(start: date(13, 0), end: date(31 + 12, 0), expected: 2, done: 2))
        #expect(day(date(14, 0), plans, recordings, now: date(31 + 1, 12)).checks.map(\.checkNumber) == [1])
        #expect(day(date(20, 0), plans, recordings, now: date(31 + 1, 12)).checks.map(\.checkNumber) == [2])
        // A third that month is an extra.
        let extra = day(date(22, 0), plans, recordings, now: date(31 + 1, 12))
        #expect(extra.checks.isEmpty)
        #expect(extra.extras.map(\.state) == [.done(changed: false, entryID: third.id)])
        // 13 Nov starts the next block.
        let next = PlanChecks.block(containing: date(31 + 13, 12), plans: plans, recordings: recordings, now: date(31 + 13, 12), calendar: calendar)
        #expect(next == PlanBlock(start: date(31 + 13, 0), end: date(31 + 30, 0), expected: 2, done: 0))
    }

    @Test func aShortMonthBlockExpectsFewer() {
        // 13 to 19 Oct: 7 of 31 days, ceil(2 x 7 / 31) = 1.
        let cut = PlanHistory([plan(.timesPerMonth(2), perDay: 1, from: date(13, 0), until: date(19, 0))])
        let block = PlanChecks.block(containing: date(15, 12), plans: cut, recordings: [], now: date(15, 12), calendar: calendar)
        #expect(block == PlanBlock(start: date(13, 0), end: date(19, 0), expected: 1, done: 0))
    }

    @Test func aNewVersionKeepsAMonthBlocksPastChecks() {
        let recordings = [entry(date(14, 9)), entry(date(20, 9))]
        var plans = PlanHistory([plan(.timesPerMonth(2), perDay: 1, from: date(13, 0), until: date(31 + 30, 0))])
        plans.adopt(plan(.everyDay, perDay: 1, from: date(25, 0), until: date(31 + 30, 0)), calendar: calendar)
        let after = day(date(20, 0), plans, recordings, now: date(26, 9))
        #expect(after.checks.map(\.checkNumber) == [2])
        #expect(after.extras.isEmpty)
        let block = PlanChecks.block(containing: date(20, 0), plans: plans, recordings: recordings, now: date(26, 9), calendar: calendar)
        #expect(block == PlanBlock(start: date(13, 0), end: date(24, 0), expected: 2, done: 2))
    }

    @Test func aMonthBlockFromThe31stClampsInShortMonths() {
        // 31 Oct to 29 Nov, then 30 Nov (31 Nov clamps) to 30 Dec... block 2 starts 30 Nov.
        let plans = PlanHistory([plan(.timesPerMonth(1), perDay: 1, from: date(31, 0), until: date(31 + 90, 0))])
        let first = PlanChecks.block(containing: date(31 + 29, 12), plans: plans, recordings: [], now: date(31 + 29, 12), calendar: calendar)
        #expect(first?.start == date(31, 0))
        #expect(first?.end == date(31 + 29, 0))
        let second = PlanChecks.block(containing: date(31 + 30, 12), plans: plans, recordings: [], now: date(31 + 30, 12), calendar: calendar)
        #expect(second?.start == date(31 + 30, 0))
    }

    @Test func nothingExpectedOutsideAVersion() {
        let plans = PlanHistory([plan(.everyDay, perDay: 2, from: date(19, 0), until: date(23, 0))])
        let before = entry(date(18, 9))
        let after = entry(date(24, 9))
        let recordings = [before, after]

        let beforeDay = day(date(18, 0), plans, recordings, now: date(25, 9))
        #expect(beforeDay.plan == nil)
        #expect(beforeDay.expected == 0)
        #expect(beforeDay.checks.isEmpty)
        #expect(beforeDay.extras.map(\.state) == [.done(changed: false, entryID: before.id)])

        let afterDay = day(date(24, 0), plans, recordings, now: date(25, 9))
        #expect(afterDay.expected == 0)
        #expect(afterDay.checks.isEmpty)
        #expect(afterDay.extras.map(\.state) == [.done(changed: false, entryID: after.id)])

        #expect(day(date(23, 0), plans, recordings, now: date(25, 9)).expected == 2)
        #expect(PlanChecks.nextRecordingDay(after: date(23, 0), plans: plans, calendar: calendar) == nil)
        #expect(PlanChecks.nextRecordingDay(after: date(17, 0), plans: plans, calendar: calendar) == date(19, 0))
    }

    @Test func aNewVersionLeavesThePastAlone() {
        let a = plan(.everyDay, perDay: 2, from: date(12, 0), until: date(31, 0))
        // Adopted mid-morning: it still starts at the start of the day.
        let b = plan(.everyDay, perDay: 1, from: date(21, 9, 30), until: date(31, 0))
        var plans = PlanHistory([a])
        plans.adopt(b, calendar: calendar)
        let morning = entry(date(20, 7))
        let afternoon = entry(date(20, 16))
        let recordings = [morning, afternoon]

        let past = day(date(20, 0), plans, recordings, now: date(21, 10))
        #expect(past.expected == 2)
        #expect(past.checks.map(\.state) == [
            .done(changed: false, entryID: morning.id),
            .done(changed: false, entryID: afternoon.id),
        ])
        #expect(past.extras.isEmpty)
        #expect(day(date(21, 0), plans, recordings, now: date(21, 10)).expected == 1)
        #expect(plans.versions.count == 2)
        #expect(plans.version(on: date(21, 0), calendar: calendar)?.perDay == 1)

        let c = plan(.everyDay, perDay: 3, from: date(21, 0), until: date(31, 0))
        plans.adopt(c, calendar: calendar)
        #expect(plans.versions.count == 2)
        #expect(plans.current == c)

        // A version that starts earlier drops the ones after it.
        let d = plan(.everyDay, perDay: 1, from: date(15, 0), until: date(31, 0))
        plans.adopt(d, calendar: calendar)
        #expect(plans.versions == [a, d])
    }

    @Test func oldDuringSignsRecordingCountsLikeAnyOther() {
        let old = entry(date(21, 7), .abnormal, context: .duringSigns)
        let result = day(date(21, 0), everyDayTwice, [old], now: date(21, 9))
        #expect(result.checks[0].state == .done(changed: true, entryID: old.id))
        #expect(result.checks[1].state == .next)
        #expect(result.extras.isEmpty)
        #expect(!isExtra(old, everyDayTwice, [old]))
    }

    @Test func recordingLinkedToANoteCountsAsTheNextCheckOrAnExtra() {
        let noteID = UUID()
        func linked(_ time: Date) -> RecordingEntry {
            var linked = entry(time)
            linked.diaryEntryID = noteID
            return linked
        }
        let first = linked(date(21, 7))
        #expect(day(date(21, 0), everyDayTwice, [first], now: date(21, 9)).checks[0].state == .done(changed: false, entryID: first.id))
        let others = [entry(date(21, 7)), entry(date(21, 8)), linked(date(21, 9))]
        let result = day(date(21, 0), everyDayTwice, others, now: date(21, 10))
        #expect(result.extras.count == 1)
        #expect(isExtra(others[2], everyDayTwice, others))
    }

    @Test func dueAfterTheNextReminder() {
        #expect(!isDue(at: date(21, 6, 59), everyDayTwice, []))
        #expect(isDue(at: date(21, 7), everyDayTwice, []))

        let first = entry(date(21, 7, 10))
        #expect(!isDue(at: date(21, 15, 59), everyDayTwice, [first]))
        #expect(isDue(at: date(21, 16), everyDayTwice, [first]))

        let second = entry(date(21, 16, 30))
        #expect(!isDue(at: date(21, 20), everyDayTwice, [first, second]))
    }

    /// An open check's time is its reminder time, whenever the earlier checks were done.
    @Test func anOpenCheckKeepsItsReminderTime() {
        let late = entry(date(21, 17))
        let result = day(date(21, 0), everyDayTwice, [late], now: date(21, 18))
        #expect(result.checks.map(\.checkNumber) == [1, 2])
        #expect(result.checks[1].time == date(21, 16))
        #expect(result.checks[1].state == .next)
        #expect(isDue(at: date(21, 15, 59), everyDayTwice, [late]) == false)
        #expect(isDue(at: date(21, 16), everyDayTwice, [late]))

        // Later open checks never come before earlier ones.
        let threeTimes = PlanHistory([plan(.everyDay, perDay: 3, from: date(12, 0), until: date(31, 0))])
        let three = PlanChecks.day(
            date(21, 0), plans: threeTimes, reminderTimes: [date(1, 7), date(1, 16), date(1, 17, 30)], recordings: [late],
            now: date(21, 18), calendar: calendar
        )
        #expect(three.checks.map(\.time) == [date(21, 17), date(21, 16), date(21, 17, 30)])

        // With no reminder, an open check shows at 23:59 and is due then.
        let noReminder = PlanChecks.day(
            date(21, 0), plans: everyDayTwice, reminderTimes: [], recordings: [], now: date(21, 9), calendar: calendar
        )
        #expect(noReminder.checks.map(\.time) == [date(21, 23, 59), date(21, 23, 59)])
        #expect(!PlanChecks.isDue(at: date(21, 23, 58), plans: everyDayTwice, reminderTimes: [], recordings: [], calendar: calendar))
        #expect(PlanChecks.isDue(at: date(21, 23, 59), plans: everyDayTwice, reminderTimes: [], recordings: [], calendar: calendar))
    }

    /// A day of a block plan is due from the first reminder while the block isn't full.
    @Test func aTimesPerWeekDayIsDueAtTheFirstReminder() {
        let plans = PlanHistory([plan(.timesPerWeek(3), perDay: 1, from: date(24, 0), until: date(31, 0))])
        #expect(!isDue(at: date(25, 6, 59), plans, []))
        #expect(isDue(at: date(25, 7), plans, []))
        let done = entry(date(25, 7, 30))
        #expect(isDue(at: date(25, 16), plans, [done]))
        // Once the block has its number, no day is due.
        let full = [entry(date(24, 8)), entry(date(25, 8)), entry(date(26, 8))]
        #expect(!isDue(at: date(27, 9), plans, full))
        // With no reminder time, a check is due all day.
        #expect(PlanChecks.isDue(at: date(25, 0, 30), plans: plans, reminderTimes: [], recordings: [], calendar: calendar))
    }

    @Test func setTimesStillUseDaySlots() {
        let times = [date(1, 8), date(1, 18)]
        let plans = PlanHistory([plan(.everyDay, perDay: 2, timing: .setTimes(times), from: date(19, 0), until: date(31, 0))])
        let recording = entry(date(21, 8, 5))
        let result = day(date(21, 0), plans, [recording], now: date(21, 9))
        #expect(result.expected == 2)
        #expect(result.checks.count == 2)
        #expect(result.checks[0].state == .done(changed: false, entryID: recording.id))
        #expect(result.checks[0].partOfDay == .morning)
        #expect(result.checks[0].checkNumber == nil)
        // DemoStore keeps the DaySlots due window for set times.
        #expect(!isDue(at: date(21, 18), plans, [recording]))
    }

    @Test func tallyCountsTodayInFull() {
        let plans = PlanHistory([plan(.everyDay, perDay: 2, from: date(19, 0), until: date(31, 0))])
        let recordings = [entry(date(19, 7)), entry(date(19, 16)), entry(date(20, 7))]
        let tally = PlanChecks.tally(
            from: date(19, 0), through: date(21, 9), plans: plans, reminderTimes: reminders, recordings: recordings,
            now: date(21, 9), calendar: calendar
        )
        #expect(tally.done == 3)
        #expect(tally.expected == 6)
    }
}
