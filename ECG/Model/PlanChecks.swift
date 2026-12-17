import Foundation

/// A day as the recording plan judges it.
nonisolated struct PlanDay {
    /// The start of the day.
    var day: Date
    /// The version in force that day, also after its `until`. Nil before the first version.
    var plan: RecordingPlan?
    /// `perDay` on recording days. 0 on other days and on every `.timesPerWeek` day: its block has the number.
    var expected: Int
    /// The expected checks and what became of them. On `.timesPerWeek` days, the recordings that counted.
    var checks: [DaySlot]
    /// Recordings that didn't count, oldest first. `isExtra` is true.
    var extras: [DaySlot]
}

/// A 7-day or calendar-month block of a `.timesPerWeek` or `.timesPerMonth` version, cut short by `until` or by the next version.
nonisolated struct PlanBlock: Equatable {
    /// The start of the first day.
    var start: Date
    /// The start of the last day, inclusive.
    var end: Date
    var expected: Int
    var done: Int
}

/// Judges each day by the plan version in force on it: which recordings count as checks, which are extras, which
/// checks are missed, and when a check is due. Recording days of a set-times version go to `DaySlots`.
nonisolated enum PlanChecks {
    /// The day's checks and extras, as things stand at `now`.
    static func day(
        _ day: Date,
        plans: PlanHistory,
        reminderTimes: [Date],
        recordings: [RecordingEntry],
        now: Date,
        calendar: Calendar = .current
    ) -> PlanDay {
        let start = calendar.startOfDay(for: day)
        let plan = plans.version(on: start, calendar: calendar)
        let ofDay = recordings
            .filter { calendar.isDate($0.date, inSameDayAs: start) }
            .sorted { $0.date < $1.date }
        // Every recording is a check or an extra, also one made from a note. Old data's `.duringSigns` is treated as `.scheduled`.
        let scheduled = ofDay
        var result = PlanDay(
            day: start,
            plan: plan,
            expected: 0,
            checks: [],
            extras: []
        )
        guard let plan, plan.expectsChecks(on: start, calendar: calendar) else {
            result.extras = scheduled.map { slot(for: $0, isExtra: true, calendar: calendar) }
            return result
        }

        if plan.days.blockRule != nil {
            let counted = countedBlock(of: plan, containing: start, plans: plans, recordings: recordings, calendar: calendar)?.counted ?? []
            for entry in scheduled {
                if let index = counted.firstIndex(where: { $0.id == entry.id }) {
                    result.checks.append(slot(for: entry, checkNumber: index + 1, calendar: calendar))
                } else {
                    result.extras.append(slot(for: entry, isExtra: true, calendar: calendar))
                }
            }
        } else if case .setTimes(let times) = plan.timing {
            let schedule = times.map { ScheduledTime(time: $0) }
            result.checks = DaySlots.slots(on: start, schedule: schedule, recordings: scheduled, now: now, calendar: calendar)
            result.extras = DaySlots.extras(on: start, schedule: schedule, recordings: scheduled, calendar: calendar)
            result.expected = result.checks.count
        } else {
            (result.checks, result.extras) = atRest(
                plan: plan, day: start, scheduled: scheduled, reminderTimes: reminderTimes, now: now, calendar: calendar
            )
            result.expected = plan.perDay
        }
        return result
    }

    /// The block of a `.timesPerWeek` or `.timesPerMonth` version that holds `day`. Nil on days of other versions and on days no version covers.
    static func block(
        containing day: Date,
        plans: PlanHistory,
        recordings: [RecordingEntry],
        now: Date,
        calendar: Calendar = .current
    ) -> PlanBlock? {
        guard let plan = plans.version(on: day, calendar: calendar),
              let found = countedBlock(of: plan, containing: day, plans: plans, recordings: recordings, calendar: calendar)
        else { return nil }
        return PlanBlock(start: found.start, end: found.end, expected: found.expected, done: found.counted.count)
    }

    /// Whether today's next check is due at `now`: a check is still open and its reminder time has come.
    /// Only for at-rest versions. Set-times versions keep the `DaySlots` due window, so they return
    /// false here.
    static func isDue(
        at now: Date,
        plans: PlanHistory,
        reminderTimes: [Date],
        recordings: [RecordingEntry],
        calendar: Calendar = .current
    ) -> Bool {
        let today = calendar.startOfDay(for: now)
        guard let plan = plans.version(on: today, calendar: calendar),
              plan.timing == .atRest,
              plan.expectsChecks(on: today, calendar: calendar)
        else { return false }
        let checks = day(today, plans: plans, reminderTimes: reminderTimes, recordings: recordings, now: now, calendar: calendar)
            .checks
        if plan.days.blockRule != nil {
            // A check waits for the first reminder, or is due all day without one, while the block isn't full. 
            guard let current = block(containing: today, plans: plans, recordings: recordings, now: now, calendar: calendar),
                  current.done < current.expected
            else { return false }
            guard !reminderTimes.isEmpty else { return true }
            return now >= reminderTime(0, on: today, reminderTimes: reminderTimes, calendar: calendar)
        }
        // The open check is due from its reminder time, or from 23:59 when it has none.
        guard let open = checks.first(where: { !isDone($0) }), let number = open.checkNumber else { return false }
        return now >= reminderTime(number - 1, on: today, reminderTimes: reminderTimes, calendar: calendar)
    }

    /// The start of the first recording day after `day`, under the version in force on each day. Nil when none is left.
    static func nextRecordingDay(after day: Date, plans: PlanHistory, calendar: Calendar = .current) -> Date? {
        guard let lastDay = plans.versions.map({ calendar.startOfDay(for: $0.until) }).max() else { return nil }
        var candidate = dayAfter(calendar.startOfDay(for: day), calendar: calendar)
        while candidate <= lastDay {
            if plans.version(on: candidate, calendar: calendar)?.expectsChecks(on: candidate, calendar: calendar) == true {
                return candidate
            }
            candidate = dayAfter(candidate, calendar: calendar)
        }
        return nil
    }

    /// Whether `entry`, one of `recordings`, was recorded on top of the plan.
    static func isExtra(
        _ entry: RecordingEntry,
        plans: PlanHistory,
        reminderTimes: [Date],
        recordings: [RecordingEntry],
        calendar: Calendar = .current
    ) -> Bool {
        return day(entry.date, plans: plans, reminderTimes: reminderTimes, recordings: recordings, now: entry.date, calendar: calendar)
            .extras.contains { if case .done(_, let id) = $0.state { id == entry.id } else { false } }
    }

    /// Counted checks from `start` through `end`, and the checks expected over those days. Every day counts in full,
    /// and a `.timesPerWeek` block that overlaps the range adds its whole number.
    static func tally(
        from start: Date,
        through end: Date,
        plans: PlanHistory,
        reminderTimes: [Date],
        recordings: [RecordingEntry],
        now: Date,
        calendar: Calendar = .current
    ) -> (done: Int, expected: Int) {
        var done = 0
        var expected = 0
        var blockStarts: Set<Date> = []
        var date = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        while date <= last {
            let planDay = day(date, plans: plans, reminderTimes: reminderTimes, recordings: recordings, now: now, calendar: calendar)
            done += planDay.checks.filter(isDone).count
            expected += planDay.expected
            if let found = block(containing: date, plans: plans, recordings: recordings, now: now, calendar: calendar),
               blockStarts.insert(found.start).inserted {
                expected += found.expected
            }
            date = dayAfter(date, calendar: calendar)
        }
        return (done, expected)
    }

    // MARK: - Rules

    /// An at-rest recording day: every scheduled recording counts, in time order, until `perDay`
    /// is reached; later ones are extras. An open check's time is its reminder time, or 23:59 when it has none.
    private static func atRest(
        plan: RecordingPlan,
        day: Date,
        scheduled: [RecordingEntry],
        reminderTimes: [Date],
        now: Date,
        calendar: Calendar
    ) -> (checks: [DaySlot], extras: [DaySlot]) {
        var counted: [RecordingEntry] = []
        var extras: [DaySlot] = []
        for entry in scheduled {
            if counted.count < plan.perDay {
                counted.append(entry)
            } else {
                extras.append(slot(for: entry, isExtra: true, calendar: calendar))
            }
        }
        var checks = counted.enumerated().map { index, entry in
            slot(for: entry, checkNumber: index + 1, calendar: calendar)
        }

        let isOver = now >= dayAfter(day, calendar: calendar)
        let isToday = !isOver && now >= day
        let dayEnd = lastMinute(of: day, calendar: calendar)
        var nextTaken = false
        let openTimes = openCheckTimes(
            perDay: plan.perDay, counted: counted.count, on: day, reminderTimes: reminderTimes, calendar: calendar
        )
        for (offset, earliest) in openTimes.enumerated() {
            let index = counted.count + offset
            let time = min(earliest, dayEnd)
            let state: SlotState
            if isOver {
                state = .missed
            } else if isToday, !nextTaken {
                nextTaken = true
                state = .next
            } else {
                state = .upcoming
            }
            checks.append(DaySlot(
                time: time,
                state: state,
                partOfDay: PartOfDay(hour: calendar.component(.hour, from: time)),
                checkNumber: index + 1
            ))
        }
        return (checks, extras)
    }

    /// The `.timesPerWeek` or `.timesPerMonth` block that holds `day`, and the recordings that counted in it, in time order.
    /// Blocks are 7 calendar days, or calendar months, from `effectiveFrom`, ending early at `until` or the day before the next version.
    /// Every scheduled recording counts, in time order, until the block has its number; later ones are extras. A block cut short by a later version keeps
    /// counting up to the number it had without that version, so a new version never turns its past checks into extras.
    private static func countedBlock(
        of plan: RecordingPlan,
        containing day: Date,
        plans: PlanHistory,
        recordings: [RecordingEntry],
        calendar: Calendar
    ) -> (start: Date, end: Date, expected: Int, counted: [RecordingEntry])? {
        guard let rule = plan.days.blockRule, plan.expectsChecks(on: day, calendar: calendar) else { return nil }
        let perBlock = rule.count
        let day = calendar.startOfDay(for: day)
        let from = calendar.startOfDay(for: plan.effectiveFrom)
        let start: Date
        let fullEnd: Date
        switch rule.unit {
        case .week:
            let elapsed = calendar.dateComponents([.day], from: from, to: day).day ?? 0
            guard let weekStart = calendar.date(byAdding: .day, value: elapsed / 7 * 7, to: from),
                  let weekEnd = calendar.date(byAdding: .day, value: 6, to: weekStart)
            else { return nil }
            (start, fullEnd) = (weekStart, weekEnd)
        case .month:
            // Always counted from `from`, so a 31st start clamps in short months and comes back after them.
            func monthStart(_ index: Int) -> Date? { calendar.date(byAdding: .month, value: index, to: from) }
            var index = max(calendar.dateComponents([.month], from: from, to: day).month ?? 0, 0)
            while let next = monthStart(index + 1), next <= day { index += 1 }
            guard let monthBegin = monthStart(index),
                  let nextBegin = monthStart(index + 1),
                  let monthEnd = calendar.date(byAdding: .day, value: -1, to: nextBegin)
            else { return nil }
            (start, fullEnd) = (monthBegin, monthEnd)
        }
        let ownEnd = min(fullEnd, calendar.startOfDay(for: plan.until))
        var end = ownEnd
        if let next = plans.versions.first(where: { calendar.startOfDay(for: $0.effectiveFrom) > day }),
           let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: next.effectiveFrom)) {
            end = min(end, dayBefore)
        }
        // min(days, ceil(N × days / block length)) for the block running from `start` through `last`.
        func number(through last: Date) -> Int {
            let length = (calendar.dateComponents([.day], from: start, to: last).day ?? 0) + 1
            let blockLength = (calendar.dateComponents([.day], from: start, to: fullEnd).day ?? 0) + 1
            return min(length, Int(ceil(Double(perBlock * length) / Double(blockLength))))
        }
        let cap = number(through: ownEnd)

        let afterEnd = dayAfter(end, calendar: calendar)
        var counted: [RecordingEntry] = []
        let inBlock = recordings
            .filter { $0.date >= start && $0.date < afterEnd }
            .sorted { $0.date < $1.date }
        for entry in inBlock where counted.count < cap {
            counted.append(entry)
        }
        return (start, end, max(number(through: end), counted.count), counted)
    }

    // MARK: - Helpers

    private static func slot(
        for entry: RecordingEntry,
        isExtra: Bool = false,
        checkNumber: Int? = nil,
        calendar: Calendar
    ) -> DaySlot {
        DaySlot(
            time: entry.date,
            state: .done(changed: entry.status.needsDoctor, entryID: entry.id),
            partOfDay: PartOfDay(hour: calendar.component(.hour, from: entry.date)),
            isExtra: isExtra,
            checkNumber: checkNumber
        )
    }

    private static func isDone(_ slot: DaySlot) -> Bool {
        if case .done = slot.state { true } else { false }
    }

    /// The time of each open at-rest check on `day`: its reminder time, or 23:59 without one.
    /// `counted` checks are done already. Each open check is also no earlier than the one before, so they stay in order.
    static func openCheckTimes(
        perDay: Int,
        counted: Int,
        on day: Date,
        reminderTimes: [Date],
        calendar: Calendar
    ) -> [Date] {
        var notBefore = day
        return (counted..<max(perDay, counted)).map { index in
            let earliest = max(reminderTime(index, on: day, reminderTimes: reminderTimes, calendar: calendar), notBefore)
            notBefore = earliest
            return earliest
        }
    }

    /// Reminder `index`'s hour and minute on `day`, or 23:59 that day when there's no such reminder.
    private static func reminderTime(_ index: Int, on day: Date, reminderTimes: [Date], calendar: Calendar) -> Date {
        guard reminderTimes.indices.contains(index) else { return lastMinute(of: day, calendar: calendar) }
        let parts = calendar.dateComponents([.hour, .minute], from: reminderTimes[index])
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day)
            ?? lastMinute(of: day, calendar: calendar)
    }

    /// 23:59 on `day`.
    private static func lastMinute(of day: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? day
    }

    /// The start of the next calendar day.
    static func dayAfter(_ day: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: 1, to: day) ?? .distantFuture
    }
}
