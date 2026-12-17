import Foundation
import UserNotifications

/// One dated reminder. `id` is "plan-yyyyMMdd-k": the day, and the check's number from 0.
nonisolated struct PlannedReminder: Equatable {
    var id: String
    var date: Date
}

/// Local notifications at the child's recording times, with Snooze and Start actions.
enum ReminderScheduler {
    static let categoryID = "RECORDING_REMINDER"
    static let snoozeActionID = "SNOOZE"
    static let startActionID = "START"
    static let snoozeInterval: TimeInterval = 15 * 60
    private static let planPrefix = "plan-"
    /// Repeating requests of earlier versions, removed on every reschedule.
    private static let legacyPrefix = "daily-"

    /// When the parent is reminded each day: the doctor's set times, or the parent's own times while the plan is at rest.
    nonisolated static func dailyTimes(for plan: RecordingPlan, reminderTimes: [Date]) -> [Date] {
        switch plan.timing {
        case .setTimes(let times): times
        case .atRest: Array(reminderTimes.prefix(plan.perDay))
        }
    }

    static func registerCategory() {
        let snooze = UNNotificationAction(identifier: snoozeActionID, title: String(localized: "Snooze 15 minutes"))
        let start = UNNotificationAction(identifier: startActionID, title: String(localized: "Start now"), options: [.foreground])
        let category = UNNotificationCategory(identifier: categoryID, actions: [start, snooze], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// The reminders for the next `days` days, as things stand at `now`. A reminder is planned for each check still open
    /// on a recording day, from the day's plan version, at its time after `now`, up to that version's `until`.
    /// An open at-rest check is planned at the earliest time it could count, not before its reminder time, and not at all
    /// when that falls after the day ends. At most 3 a day, so 14 days stay under the 64 requests iOS keeps.
    nonisolated static func plannedReminders(
        from now: Date,
        days: Int = 14,
        plans: PlanHistory,
        reminderTimes: [Date],
        recordings: [RecordingEntry],
        calendar: Calendar = .current
    ) -> [PlannedReminder] {
        var result: [PlannedReminder] = []
        var day = calendar.startOfDay(for: now)
        for _ in 0..<max(days, 0) {
            defer { day = PlanChecks.dayAfter(day, calendar: calendar) }
            let planDay = PlanChecks.day(day, plans: plans, reminderTimes: reminderTimes, recordings: recordings, now: now, calendar: calendar)
            guard let plan = planDay.plan, plan.expectsChecks(on: day, calendar: calendar) else { continue }
            let counted = planDay.checks.filter { if case .done = $0.state { true } else { false } }
            let times: [(number: Int, time: Date)]
            switch (plan.days.blockRule != nil, plan.timing) {
            case (true, _):
                guard let block = PlanChecks.block(containing: day, plans: plans, recordings: recordings, now: now, calendar: calendar),
                      block.done < block.expected,
                      let first = dailyTimes(for: plan, reminderTimes: reminderTimes).first
                else { continue }
                times = [(0, onDay(day, at: first, calendar: calendar))]
            case (false, .setTimes):
                // The day's set times in time order. A check done early, inside its window, takes its own time away,
                // not the first one still open.
                times = planDay.checks.enumerated().compactMap { offset, slot in
                    if case .done = slot.state { return nil }
                    return (offset, slot.time)
                }
            case (false, .atRest):
                let open = PlanChecks.openCheckTimes(
                    perDay: plan.perDay, counted: counted.count, on: day, reminderTimes: reminderTimes, calendar: calendar
                )
                times = open.enumerated().compactMap { offset, time in
                    let number = counted.count + offset
                    guard reminderTimes.indices.contains(number) else { return nil }
                    return (number, time)
                }
            }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let stamp = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            for (number, time) in times where time > now {
                result.append(PlannedReminder(id: "\(planPrefix)\(stamp)-\(number)", date: time))
            }
        }
        return result
    }

    private nonisolated static func onDay(_ day: Date, at time: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    /// Replaces every plan reminder, and the repeating ones of earlier versions, with `reminders`, one-off.
    /// An empty list just removes them.
    static func reschedule(child: ChildProfile, plan: RecordingPlan, reminders: [PlannedReminder], journalMinutes: Int? = nil) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled else { return }
        center.removePendingNotificationRequests(
            withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(planPrefix) || $0.hasPrefix(legacyPrefix) }
        )
        center.removePendingNotificationRequests(withIdentifiers: ["journal.daily"])
        if let minutes = journalMinutes, (0..<1440).contains(minutes), !Task.isCancelled {
            let content = UNMutableNotificationContent()
            content.title = "How was \(child.firstName)'s day?"
            content.body = "Add activities and notes to the journal while you remember them."
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60), repeats: true)
            try? await center.add(UNNotificationRequest(identifier: "journal.daily", content: content, trigger: trigger))
            if Task.isCancelled { center.removePendingNotificationRequests(withIdentifiers: ["journal.daily"]); return }
        }
        for reminder in reminders {
            guard !Task.isCancelled else { return }
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(
                identifier: reminder.id, content: content(for: child, plan: plan), trigger: trigger
            ))
            if Task.isCancelled {
                center.removePendingNotificationRequests(withIdentifiers: [reminder.id])
                return
            }
        }
    }

    /// Disabling reminders or deleting a profile also clears a previously snoozed reminder.
    static func cancelAll() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    static func scheduleSnooze(for child: ChildProfile, plan: RecordingPlan) async {
        await scheduleOnce(after: snoozeInterval, identifier: "snooze", child: child, plan: plan)
    }

    /// For demos: a reminder a few seconds from now.
    static func scheduleTest(after seconds: TimeInterval, child: ChildProfile, plan: RecordingPlan) async {
        await scheduleOnce(after: seconds, identifier: "test", child: child, plan: plan)
    }

    private static func scheduleOnce(after seconds: TimeInterval, identifier: String, child: ChildProfile, plan: RecordingPlan) async {
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: identifier, content: content(for: child, plan: plan), trigger: trigger
        ))
    }

    private static func content(for child: ChildProfile, plan: RecordingPlan) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Time for \(child.firstName)'s heart recording")
        content.body = String(localized: "About \(plan.durationMinutes) minutes. Tap to start, or snooze for 15 minutes.")
        content.sound = .default
        content.categoryIdentifier = categoryID
        return content
    }
}
