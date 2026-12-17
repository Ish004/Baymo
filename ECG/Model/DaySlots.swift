import Foundation

nonisolated enum SlotState: Equatable {
    /// Recorded. `changed` when the result was unsure or abnormal.
    case done(changed: Bool, entryID: RecordingEntry.ID)
    case missed
    case upcoming
    /// The first slot still to do today.
    case next
}

nonisolated enum PartOfDay: Sendable {
    case morning
    case afternoon
    case evening

    /// Before 12:00, before 17:00, otherwise.
    init(hour: Int) {
        self = hour < 12 ? .morning : (hour < 17 ? .afternoon : .evening)
    }
}

nonisolated struct DaySlot {
    var time: Date
    var state: SlotState
    var partOfDay: PartOfDay
    /// A recording made on top of the schedule. `time` is when it was made.
    var isExtra = false
    /// Which check this is, from 1, on at-rest plans: of the day, or of the block for a number of times a week.
    /// Nil for set times, extras and during-signs recordings.
    var checkNumber: Int? = nil
}

/// Matches the doctor's schedule to what was recorded, for the week strip and the Today card.
/// Placeholder rules: a recording counts toward the closest scheduled time whose window it falls in, from an hour
/// before until the time would be missed, two hours after. Any other recording is an extra one: parents can record
/// whenever they want. A slot more than two hours in the past with no recording is missed.
nonisolated enum DaySlots {
    static let missedAfter: TimeInterval = 2 * 3600
    /// How early a recording still counts toward a scheduled time.
    static let countsFrom: TimeInterval = 3600

    /// Whether a recording made at `date` counts toward the check scheduled at `time`.
    static func counts(_ date: Date, toward time: Date) -> Bool {
        date >= time.addingTimeInterval(-countsFrom) && date <= time.addingTimeInterval(missedAfter)
    }

    /// The day's scheduled checks and what became of them.
    static func slots(
        on day: Date,
        schedule: [ScheduledTime],
        recordings: [RecordingEntry],
        now: Date,
        calendar: Calendar = .current
    ) -> [DaySlot] {
        plan(on: day, schedule: schedule, recordings: recordings, now: now, calendar: calendar).slots
    }

    /// The day's extra recordings, oldest first.
    static func extras(
        on day: Date,
        schedule: [ScheduledTime],
        recordings: [RecordingEntry],
        calendar: Calendar = .current
    ) -> [DaySlot] {
        plan(on: day, schedule: schedule, recordings: recordings, now: day, calendar: calendar).extras
    }

    private static func plan(
        on day: Date,
        schedule: [ScheduledTime],
        recordings: [RecordingEntry],
        now: Date,
        calendar: Calendar
    ) -> (slots: [DaySlot], extras: [DaySlot]) {
        let times: [Date] = schedule.compactMap { slot in
            let parts = calendar.dateComponents([.hour, .minute], from: slot.time)
            return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day)
        }.sorted()

        // Each recording goes to the closest time whose window it falls in; per time the closest recording wins.
        var candidates: [Int: [RecordingEntry]] = [:]
        var extraEntries: [RecordingEntry] = []
        for entry in recordings where calendar.isDate(entry.date, inSameDayAs: day) {
            let index = times.indices
                .filter { counts(entry.date, toward: times[$0]) }
                .min { abs(times[$0].timeIntervalSince(entry.date)) < abs(times[$1].timeIntervalSince(entry.date)) }
            if let index {
                candidates[index, default: []].append(entry)
            } else {
                extraEntries.append(entry)
            }
        }
        var recordingForSlot: [Int: RecordingEntry] = [:]
        for (index, entries) in candidates {
            let closest = entries.sorted { abs($0.date.timeIntervalSince(times[index])) < abs($1.date.timeIntervalSince(times[index])) }
            recordingForSlot[index] = closest[0]
            extraEntries += closest.dropFirst()
        }

        let isToday = calendar.isDate(day, inSameDayAs: now)
        var nextTaken = false
        let slots = times.enumerated().map { index, time in
            let state: SlotState
            if let entry = recordingForSlot[index] {
                state = .done(changed: entry.status.needsDoctor, entryID: entry.id)
            } else if now.timeIntervalSince(time) > missedAfter {
                state = .missed
            } else if isToday, !nextTaken {
                nextTaken = true
                state = .next
            } else {
                state = .upcoming
            }
            return DaySlot(time: time, state: state, partOfDay: PartOfDay(hour: calendar.component(.hour, from: time)))
        }
        let extras = extraEntries.sorted { $0.date < $1.date }.map { entry in
            DaySlot(
                time: entry.date,
                state: .done(changed: entry.status.needsDoctor, entryID: entry.id),
                partOfDay: PartOfDay(hour: calendar.component(.hour, from: entry.date)),
                isExtra: true
            )
        }
        return (slots, extras)
    }

    /// A day of the week strip: its scheduled checks and its extra recordings.
    typealias Day = (day: Date, slots: [DaySlot], extras: [DaySlot])

    /// The week with `day`, from the calendar's first weekday (the iPhone's region), as things stand at `now`.
    static func week(
        containing day: Date,
        now: Date,
        schedule: [ScheduledTime],
        recordings: [RecordingEntry],
        calendar: Calendar = .current
    ) -> [Day] {
        let monday = weekCalendar(calendar)
        let start = weekStart(of: day, calendar: monday)
        return (0..<7).compactMap { offset in
            guard let day = monday.date(byAdding: .day, value: offset, to: start) else { return nil }
            let dayPlan = plan(on: day, schedule: schedule, recordings: recordings, now: now, calendar: monday)
            return (day: day, slots: dayPlan.slots, extras: dayPlan.extras)
        }
    }

    /// The first day of each week from the one with `first` to the one with `last`, oldest first.
    static func weekStarts(from first: Date, through last: Date, calendar: Calendar = .current) -> [Date] {
        let monday = weekCalendar(calendar)
        let end = weekStart(of: last, calendar: monday)
        var starts: [Date] = []
        var start = weekStart(of: min(first, last), calendar: monday)
        while start <= end {
            starts.append(start)
            guard let next = monday.date(byAdding: .weekOfYear, value: 1, to: start) else { break }
            start = next
        }
        return starts
    }

    /// Weeks start on the calendar's own first weekday, so they follow the iPhone's region.
    private static func weekCalendar(_ calendar: Calendar) -> Calendar { calendar }

    private static func weekStart(of date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}
