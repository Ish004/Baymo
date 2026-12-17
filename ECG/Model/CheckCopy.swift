import Foundation

/// What a row of the day is.
nonisolated enum SlotKind {
    case check, extra
}

/// The wording for checks on Home and History. Draft wording.
nonisolated enum CheckCopy {
    /// "Check 1 of 2", "Morning · 08:00" or "Extra · 13:40". `expected` is the checks of the
    /// day, or of the block on a number of times a week.
    static func rowTitle(for slot: DaySlot, kind: SlotKind, expected: Int) -> String {
        let time = slot.time.formatted(.dateTime.hour().minute())
        switch kind {
        case .extra:
            return String(localized: "Extra · \(time)")
        case .check:
            guard let number = slot.checkNumber else { return String(localized: "\(slot.partOfDay.title) · \(time)") }
            return expected >= number
                ? String(localized: "Check \(number) of \(expected)")
                : String(localized: "Check \(number)")
        }
    }

    /// One sentence for the day's checks.
    static func daySummary(_ day: PlanDay, isToday: Bool) -> String {
        let checks = day.checks
        let total = day.expected > 0 ? day.expected : checks.count
        if total == 0 { return String(localized: "No checks planned today.") }
        let isDone = { (slot: DaySlot) in if case .done = slot.state { true } else { false } }
        let done = checks.filter(isDone).count
        if isToday, checks.contains(where: { $0.state == .next || $0.state == .upcoming }) {
            return String(localized: "\(done) of \(total) checks done so far.")
        }
        if let index = checks.firstIndex(where: { if case .done(changed: true, _) = $0.state { true } else { false } }) {
            let number = checks[index].checkNumber ?? index + 1
            return String(localized: "A change in check \(number), see the result.")
        }
        let missed = checks.filter { $0.state == .missed }.count
        if missed > 0 { return String(localized: "\(missed) of \(total) checks missed.") }
        return total == 1
            ? String(localized: "The recording is saved.")
            : String(localized: "All \(total) recordings are saved.")
    }

    /// "1 of 3 this week" or "1 of 3 this month", for a block that is still running.
    static func blockLine(done: Int, expected: Int, unit: PlanBlockUnit) -> String {
        switch unit {
        case .week: String(localized: "\(done) of \(expected) this week")
        case .month: String(localized: "\(done) of \(expected) this month")
        }
    }

    /// For accessibility labels: "a change in check 2" or "check 1 missed". Nil for a check that is fine or still to come.
    static func note(for slot: DaySlot) -> String? {
        switch slot.state {
        case .done(changed: true, _):
            if let number = slot.checkNumber { return String(localized: "a change in check \(number)") }
            return String(localized: "a change in the \(slot.partOfDay.noun)")
        case .missed:
            if let number = slot.checkNumber { return String(localized: "check \(number) missed") }
            return String(localized: "the \(slot.partOfDay.noun) check missed")
        case .done(changed: false, _), .next, .upcoming:
            return nil
        }
    }
}
