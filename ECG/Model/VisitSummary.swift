import Foundation

/// One sign counted since the last visit, with what usually went with it.
nonisolated struct SignCount: Equatable {
    var sign: Symptom
    var times: Int
    /// The most common activity among the diary entries with this sign. Nil when none said.
    var topActivity: DiaryActivity?
    var topActivityCount: Int
    /// The start hour of the most common 2-hour block, at even hours. Nil when no diary entry has this sign.
    var topBlockStartHour: Int?
}

/// What happened since the last visit, for the doctor's home. Plain counts, no model involved.
nonisolated struct VisitSummary {
    var checksDone: Int
    var checksExpected: Int
    /// Analysed recordings whose status requests doctor review. Unanalysed captures are excluded.
    var changes: Int
    /// Diary entries, plus recordings with ticked signs and no linked diary entry.
    var signs: Int
    /// One per day from the last visit through today.
    var days: [(day: Date, done: Int, expected: Int, hasSigns: Bool)]

    static func make(
        since lastVisit: Date,
        through now: Date,
        plans: PlanHistory,
        reminderTimes: [Date],
        recordings: [RecordingEntry],
        diary: [DiaryEntry],
        calendar: Calendar = .current
    ) -> VisitSummary {
        let start = calendar.startOfDay(for: lastVisit)
        let recent = recordings.filter { $0.date >= start }
        // A note with no signs is no sign to count.
        let entries = diary.filter { $0.startedAt >= start && !$0.signs.isEmpty }
        let unlinkedWithSigns = recent.filter { $0.diaryEntryID == nil && !$0.symptoms.isEmpty }
        let tally = PlanChecks.tally(
            from: start, through: now, plans: plans, reminderTimes: reminderTimes, recordings: recordings, now: now, calendar: calendar
        )

        var days: [(day: Date, done: Int, expected: Int, hasSigns: Bool)] = []
        var day = start
        let last = calendar.startOfDay(for: now)
        while day <= last {
            let planDay = PlanChecks.day(
                day, plans: plans, reminderTimes: reminderTimes, recordings: recordings, now: now, calendar: calendar
            )
            let done = planDay.checks.filter { if case .done = $0.state { true } else { false } }.count
            let hasSigns = entries.contains { calendar.isDate($0.startedAt, inSameDayAs: day) }
                || unlinkedWithSigns.contains { calendar.isDate($0.date, inSameDayAs: day) }
            days.append((day, done, max(planDay.expected, planDay.checks.count), hasSigns))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        return VisitSummary(
            checksDone: tally.done,
            checksExpected: tally.expected,
            changes: recent.filter { $0.status.needsDoctor }.count,
            signs: entries.count + unlinkedWithSigns.count,
            days: days
        )
    }

    /// Diary entries since the last visit that note a medicine.
    static func medicineCount(since lastVisit: Date, diary: [DiaryEntry], calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: lastVisit)
        return diary.filter { $0.startedAt >= start && !$0.medicine.isEmpty }.count
    }

    /// One count per sign, most often first, then in table order. A recording's signs count only without a linked diary entry.
    static func signCounts(
        since lastVisit: Date,
        recordings: [RecordingEntry],
        diary: [DiaryEntry],
        calendar: Calendar = .current
    ) -> [SignCount] {
        let start = calendar.startOfDay(for: lastVisit)
        // A note with no signs is no sign to count.
        let entries = diary.filter { $0.startedAt >= start && !$0.signs.isEmpty }
        let unlinked = recordings.filter { $0.date >= start && $0.diaryEntryID == nil }
        let counts: [SignCount] = Symptom.allCases.compactMap { sign in
            let withSign = entries.filter { $0.signs.contains(sign) }
            let times = withSign.count + unlinked.filter { $0.symptoms.contains(sign) }.count
            guard times > 0 else { return nil }

            var activities: [DiaryActivity: Int] = [:]
            for activity in withSign.compactMap(\.activity) { activities[activity, default: 0] += 1 }
            let topActivity = DiaryActivity.allCases
                .filter { activities[$0] != nil }
                .max { (activities[$0] ?? 0) < (activities[$1] ?? 0) }

            var blocks: [Int: Int] = [:]
            for entry in withSign {
                let hour = calendar.component(.hour, from: entry.startedAt)
                blocks[hour / 2 * 2, default: 0] += 1
            }
            let topBlock = blocks.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.first?.key

            return SignCount(
                sign: sign,
                times: times,
                topActivity: topActivity,
                topActivityCount: topActivity.flatMap { activities[$0] } ?? 0,
                topBlockStartHour: topBlock
            )
        }
        // `sorted` isn't stable, so break ties by table order.
        return counts.enumerated()
            .sorted { $0.element.times != $1.element.times ? $0.element.times > $1.element.times : $0.offset < $1.offset }
            .map(\.element)
    }
}
