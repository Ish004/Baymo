import Foundation
import Testing
@testable import ECG

struct DaySlotsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        // A Monday-first region; weeks follow the calendar's own first weekday.
        calendar.firstWeekday = 2
        return calendar
    }

    /// 2026-10-21 is a Wednesday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    private var schedule: [ScheduledTime] {
        [ScheduledTime(time: date(1, 8)), ScheduledTime(time: date(1, 18))]
    }

    private func entry(_ date: Date, _ status: RecordingStatus = .noChange) -> RecordingEntry {
        RecordingEntry(date: date, duration: 300, status: status, heartRate: 100, reasons: [], notes: "", symptoms: [], device: .vest)
    }

    private func slots(now: Date, recordings: [RecordingEntry] = []) -> [DaySlot] {
        DaySlots.slots(on: date(21, 0), schedule: schedule, recordings: recordings, now: now, calendar: calendar)
    }

    @Test func aRecordingNearASlotMakesItDone() {
        let recording = entry(date(21, 8, 5))
        let result = slots(now: date(21, 9), recordings: [recording])
        #expect(result[0].state == .done(changed: false, entryID: recording.id))
        #expect(result[0].partOfDay == .morning)
        #expect(result[1].partOfDay == .evening)
    }

    @Test func aChangeIsMarked() {
        let recording = entry(date(21, 18, 3), .abnormal)
        let result = slots(now: date(21, 19), recordings: [recording])
        #expect(result[1].state == .done(changed: true, entryID: recording.id))
    }

    @Test func aRecordingUpToAnHourEarlyCounts() {
        let recording = entry(date(21, 17, 5), .unsure)
        let result = slots(now: date(21, 17, 30), recordings: [recording])
        #expect(result[1].state == .done(changed: true, entryID: recording.id))
    }

    /// Parents can record whenever they want: outside any window, a recording is extra and the check stays open.
    @Test func aRecordingOutsideTheWindowsIsExtra() {
        let recording = entry(date(21, 14), .unsure)
        let result = slots(now: date(21, 15), recordings: [recording])
        #expect(result[0].state == .missed)
        #expect(result[1].state == .next)
        let extras = DaySlots.extras(on: date(21, 0), schedule: schedule, recordings: [recording], calendar: calendar)
        #expect(extras.map(\.state) == [.done(changed: true, entryID: recording.id)])
        #expect(extras.allSatisfy { $0.isExtra })
    }

    @Test func aSecondRecordingForADoneCheckIsExtra() {
        let check = entry(date(21, 18, 2))
        let again = entry(date(21, 18, 40))
        let result = slots(now: date(21, 19), recordings: [again, check])
        #expect(result[1].state == .done(changed: false, entryID: check.id))
        let extras = DaySlots.extras(on: date(21, 0), schedule: schedule, recordings: [again, check], calendar: calendar)
        #expect(extras.map(\.time) == [again.date])
    }

    @Test func aSlotOverTwoHoursAgoWithoutARecordingIsMissed() {
        let result = slots(now: date(21, 10, 30))
        #expect(result[0].state == .missed)
        #expect(result[1].state == .next)
    }

    @Test func aRecentSlotIsStillNext() {
        let result = slots(now: date(21, 9, 30))
        #expect(result[0].state == .next)
        #expect(result[1].state == .upcoming)
    }

    @Test func otherDaysAreUpcomingOrMissed() {
        let future = DaySlots.slots(on: date(22, 0), schedule: schedule, recordings: [], now: date(21, 10), calendar: calendar)
        #expect(future.map(\.state) == [.upcoming, .upcoming])
        let past = DaySlots.slots(on: date(20, 0), schedule: schedule, recordings: [], now: date(21, 10), calendar: calendar)
        #expect(past.map(\.state) == [.missed, .missed])
    }

    /// The week follows the region: Monday first where that's the custom, Sunday first in Indonesia and the US.
    @Test func theWeekStartsOnTheRegionsFirstDay() {
        var mondayFirst = calendar
        mondayFirst.firstWeekday = 2
        let week = DaySlots.week(containing: date(21, 10, 30), now: date(21, 10, 30), schedule: schedule, recordings: [], calendar: mondayFirst)
        #expect(week.count == 7)
        #expect(mondayFirst.component(.weekday, from: week[0].day) == 2)
        #expect(mondayFirst.component(.day, from: week[0].day) == 19)
        #expect(mondayFirst.component(.day, from: week[6].day) == 25)
        #expect(week[2].slots.map(\.state) == [.missed, .next])

        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        let sundayWeek = DaySlots.week(containing: date(21, 10, 30), now: date(21, 10, 30), schedule: schedule, recordings: [], calendar: sundayFirst)
        #expect(sundayFirst.component(.weekday, from: sundayWeek[0].day) == 1)
        #expect(sundayFirst.component(.day, from: sundayWeek[0].day) == 18)
        #expect(sundayFirst.component(.day, from: sundayWeek[6].day) == 24)
    }

    @Test func aPastWeekIsAsThingsStandNow() {
        let recording = entry(date(14, 8, 5), .unsure)
        let week = DaySlots.week(containing: date(16, 12), now: date(21, 10, 30), schedule: schedule, recordings: [recording], calendar: calendar)
        #expect(calendar.component(.day, from: week[0].day) == 12)
        #expect(week[2].slots.map(\.state) == [.done(changed: true, entryID: recording.id), .missed])
        #expect(week.flatMap(\.slots).allSatisfy { $0.state != .next && $0.state != .upcoming })
    }

    @Test func weeksRunFromTheFirstOneToThisOne() {
        let starts = DaySlots.weekStarts(from: date(15, 8), through: date(26, 9), calendar: calendar)
        #expect(starts.map { calendar.component(.day, from: $0) } == [12, 19, 26])
        #expect(DaySlots.weekStarts(from: date(26, 9), through: date(26, 9), calendar: calendar).count == 1)
    }
}
