import Foundation

/// The parent's reminder times when nobody has picked any.
nonisolated enum ReminderDefaults {
    /// 07:00, 16:00 and 19:00, the first `count` of them.
    static func times(count: Int, calendar: Calendar = .current) -> [Date] {
        let hours = [(7, 0), (16, 0), (19, 0)]
        return hours.prefix(max(count, 0)).map { time(hour: $0.0, minute: $0.1, calendar: calendar) }
    }

    /// The reminder's name everywhere it's shown: "Daily check", or "First check", "Second check"…
    static func title(_ index: Int, of count: Int) -> String {
        if count == 1 { return String(localized: "Daily check") }
        switch index {
        case 0: return String(localized: "First check")
        case 1: return String(localized: "Second check")
        case 2: return String(localized: "Third check")
        default: return String(localized: "Check \(index + 1)")
        }
    }

    /// `times` in ascending time of day, ignoring the date.
    static func sorted(_ times: [Date], calendar: Calendar = .current) -> [Date] {
        times.sorted { minutes($0, calendar) < minutes($1, calendar) }
    }

    fileprivate static func time(hour: Int, minute: Int, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
    }

    private static func minutes(_ time: Date, _ calendar: Calendar) -> Int {
        calendar.component(.hour, from: time) * 60 + calendar.component(.minute, from: time)
    }
}

/// What the doctor is editing in the plan form, before it is saved as a plan version.
nonisolated struct PlanDraft: Equatable {
    enum DayRule: String, CaseIterable {
        case everyDay, everyOtherDay, someWeekdays, timesPerWeek, timesPerMonth

        /// A number of times a week or a month, at rest.
        var isBlock: Bool { self == .timesPerWeek || self == .timesPerMonth }
    }

    /// The times a new set time starts from, in order.
    private static let defaultSetTimes = [(8, 0), (13, 0), (18, 0)]

    var rule: DayRule {
        didSet {
            guard rule.isBlock, rule != oldValue else { return }
            perDay = 1
            atSetTimes = false
        }
    }
    /// Calendar weekday numbers, 1 = Sunday.
    var weekdays: Set<Int>
    /// 1 or more.
    var timesPerWeek: Int
    /// 1 or more.
    var timesPerMonth: Int
    /// 1...3.
    var perDay: Int {
        didSet { setTimes = Self.fitted(setTimes, count: perDay) }
    }
    var atSetTimes: Bool
    /// Kept at `perDay` entries.
    var setTimes: [Date]
    var nextVisit: Date
    var durationMinutes: Int
    var position: RecordingPosition

    init(plan: RecordingPlan, nextVisit: Date) {
        weekdays = [2, 4, 6]
        timesPerWeek = 3
        timesPerMonth = 2
        switch plan.days {
        case .everyDay: rule = .everyDay
        case .everyOtherDay: rule = .everyOtherDay
        case .weekdays(let days): rule = .someWeekdays; weekdays = days
        case .timesPerWeek(let count): rule = .timesPerWeek; timesPerWeek = count
        case .timesPerMonth(let count): rule = .timesPerMonth; timesPerMonth = count
        }
        perDay = plan.perDay
        switch plan.timing {
        case .atRest:
            atSetTimes = false
            setTimes = Self.fitted([], count: plan.perDay)
        case .setTimes(let times):
            atSetTimes = true
            setTimes = Self.fitted(times, count: plan.perDay)
        }
        self.nextVisit = nextVisit
        durationMinutes = plan.durationMinutes
        position = plan.position
    }

    /// How far ahead Until starts when there is no next visit to keep.
    static let defaultVisitGap = 14

    /// False for some weekdays with none picked, or for an Until before today.
    var canSave: Bool {
        let calendar = Calendar.current
        guard calendar.startOfDay(for: nextVisit) >= calendar.startOfDay(for: .now) else { return false }
        return rule != .someWeekdays || !weekdays.isEmpty
    }

    /// The Until the form starts on: `nextVisit` while it is still ahead, otherwise 14 days after today.
    /// At a new visit, a next visit of today is used up too.
    static func until(nextVisit: Date, startingNewVisit: Bool, now: Date = .now, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let visit = calendar.startOfDay(for: nextVisit)
        if startingNewVisit ? visit > today : visit >= today { return nextVisit }
        return calendar.date(byAdding: .day, value: defaultVisitGap, to: today) ?? nextVisit
    }

    func plan(effectiveFrom: Date) -> RecordingPlan {
        let days: PlanDays = switch rule {
        case .everyDay: .everyDay
        case .everyOtherDay: .everyOtherDay
        case .someWeekdays: .weekdays(weekdays)
        case .timesPerWeek: .timesPerWeek(timesPerWeek)
        case .timesPerMonth: .timesPerMonth(timesPerMonth)
        }
        let isWeekly = rule.isBlock
        let perDay = isWeekly ? 1 : perDay
        return RecordingPlan(
            effectiveFrom: effectiveFrom,
            until: nextVisit,
            days: days,
            perDay: perDay,
            timing: atSetTimes && !isWeekly ? .setTimes(ReminderDefaults.sorted(Self.fitted(setTimes, count: perDay))) : .atRest,
            durationMinutes: durationMinutes,
            position: position
        )
    }

    /// `times` cut to `count`, or padded with 08:00, 13:00 and 18:00.
    private static func fitted(_ times: [Date], count: Int) -> [Date] {
        var result = Array(times.prefix(count))
        while result.count < count {
            let next = defaultSetTimes[min(result.count, defaultSetTimes.count - 1)]
            result.append(ReminderDefaults.time(hour: next.0, minute: next.1, calendar: .current))
        }
        return result
    }
}
