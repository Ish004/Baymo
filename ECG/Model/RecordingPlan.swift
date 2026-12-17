import Foundation

/// Which days a plan version expects checks on.
nonisolated enum PlanDays: Equatable, Sendable, Codable {
    case everyDay
    /// Counted from the version's `effectiveFrom`.
    case everyOtherDay
    /// Calendar weekday numbers, 1 = Sunday.
    case weekdays(Set<Int>)
    /// N checks in each 7-day block counted from the version's `effectiveFrom`.
    case timesPerWeek(Int)
    /// N checks in each calendar-month block counted from the version's `effectiveFrom` (day D of one month to the day
    /// before day D of the next).
    case timesPerMonth(Int)
}

/// How long a counted block of a number-of-times plan runs.
nonisolated enum PlanBlockUnit: Equatable, Sendable {
    case week, month
}

extension PlanDays {
    /// N and the block length for `.timesPerWeek` and `.timesPerMonth`. Nil for the other rules.
    nonisolated var blockRule: (count: Int, unit: PlanBlockUnit)? {
        switch self {
        case .timesPerWeek(let count): (count, .week)
        case .timesPerMonth(let count): (count, .month)
        default: nil
        }
    }
}

nonisolated enum PlanTiming: Equatable, Sendable, Codable {
    /// Any time of day, once the child has rested.
    case atRest
    /// Hour and minute only, one per check.
    case setTimes([Date])
}

/// One version of the doctor's recording plan. Each save adds a version, so past days keep the plan they had.
nonisolated struct RecordingPlan: Equatable, Sendable, Codable {
    /// The start of the day this version took effect.
    var effectiveFrom: Date
    /// The last day, inclusive, this version expects checks: the next visit when it was saved.
    var until: Date
    var days: PlanDays
    /// 1...3. Fixed at 1 for `.timesPerWeek` and `.timesPerMonth`.
    var perDay: Int
    var timing: PlanTiming
    var durationMinutes: Int
    var position: RecordingPosition

    /// Whether `day` is a recording day under this version: from `effectiveFrom` through `until`, and one of `days`.
    /// Every day in range is a recording day for `.timesPerWeek` and `.timesPerMonth`; its blocks decide how many count.
    func expectsChecks(on day: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: day)
        let start = calendar.startOfDay(for: effectiveFrom)
        guard day >= start, day <= calendar.startOfDay(for: until) else { return false }
        switch days {
        case .everyDay, .timesPerWeek, .timesPerMonth:
            return true
        case .everyOtherDay:
            let elapsed = calendar.dateComponents([.day], from: start, to: day).day ?? 0
            return elapsed.isMultiple(of: 2)
        case .weekdays(let weekdays):
            return weekdays.contains(calendar.component(.weekday, from: day))
        }
    }

    /// What starts at a first visit: every day, twice, at rest, 5 minutes lying on the back, for two weeks from
    /// the start of `day`.
    static func defaultPlan(startingOn day: Date, calendar: Calendar = .current) -> RecordingPlan {
        let start = calendar.startOfDay(for: day)
        return RecordingPlan(
            effectiveFrom: start,
            until: calendar.date(byAdding: .day, value: 14, to: start) ?? start,
            days: .everyDay,
            perDay: 2,
            timing: .atRest,
            durationMinutes: 5,
            position: .lyingOnBack
        )
    }

    /// "Every day · twice a day · at rest · 5 min". A number of times a week leaves out the checks a day.
    var summary: String {
        let calendar = Calendar.current
        let daysText: String = switch days {
        case .everyDay:
            String(localized: "Every day")
        case .everyOtherDay:
            String(localized: "Every other day")
        case .weekdays(let weekdays):
            // Monday first.
            [2, 3, 4, 5, 6, 7, 1].filter(weekdays.contains)
                .map { calendar.shortWeekdaySymbols[$0 - 1] }
                .joined(separator: ", ")
        case .timesPerWeek(let count):
            String(localized: "\(count) times a week")
        case .timesPerMonth(let count):
            count == 1 ? String(localized: "Once a month") : String(localized: "\(count) times a month")
        }
        let timingText: String
        switch timing {
        case .atRest:
            timingText = String(localized: "at rest")
        case .setTimes(let times):
            let minutes = { (time: Date) in
                calendar.component(.hour, from: time) * 60 + calendar.component(.minute, from: time)
            }
            let list = times.sorted { minutes($0) < minutes($1) }
                .map { $0.formatted(date: .omitted, time: .shortened) }
                .formatted(.list(type: .and))
            timingText = String(localized: "at \(list)")
        }
        if days.blockRule != nil {
            return String(localized: "\(daysText) · \(timingText) · \(durationMinutes) min")
        }
        let perDayText: String = switch perDay {
        case 1: String(localized: "once a day")
        case 2: String(localized: "twice a day")
        default: String(localized: "\(perDay) times a day")
        }
        return String(localized: "\(daysText) · \(perDayText) · \(timingText) · \(durationMinutes) min")
    }
}

/// Every version of the recording plan, oldest first.
nonisolated struct PlanHistory: Equatable, Sendable, Codable {
    private(set) var versions: [RecordingPlan]

    init(_ versions: [RecordingPlan]) {
        self.versions = versions.sorted { $0.effectiveFrom < $1.effectiveFrom }
    }

    /// The latest version.
    var current: RecordingPlan? { versions.last }

    /// The version in force on `day`: the latest one that started on or before it.
    func version(on day: Date, calendar: Calendar = .current) -> RecordingPlan? {
        let day = calendar.startOfDay(for: day)
        return versions.last { calendar.startOfDay(for: $0.effectiveFrom) <= day }
    }

    /// Starts `plan` at the start of its `effectiveFrom` day, replacing a version that starts the same day and dropping later ones.
    mutating func adopt(_ plan: RecordingPlan, calendar: Calendar = .current) {
        var plan = plan
        plan.effectiveFrom = calendar.startOfDay(for: plan.effectiveFrom)
        versions.removeAll { calendar.startOfDay(for: $0.effectiveFrom) >= plan.effectiveFrom }
        versions.append(plan)
    }
}
