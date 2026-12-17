import Foundation

/// One item of a day's timeline: a scheduled check, an extra recording, or a sign
/// noted in the diary.
nonisolated enum TimelineItem: Identifiable {
    case check(DaySlot, expected: Int)
    case extra(DaySlot)
    case diary(DiaryEntry)

    var id: String {
        switch self {
        case .check(let slot, _): "check-\(slot.time.timeIntervalSinceReferenceDate)"
        case .extra(let slot): "extra-\(slot.time.timeIntervalSinceReferenceDate)"
        case .diary(let entry): "diary-\(entry.id.uuidString)"
        }
    }

    var time: Date {
        switch self {
        case .check(let slot, _), .extra(let slot): slot.time
        case .diary(let entry): entry.startedAt
        }
    }
}

/// Puts a day's checks, extras and diary entries in one list, in time order.
nonisolated enum DayTimeline {
    /// `diary` may hold other days: only the entries whose sign started on `day` are used.
    static func items(day: PlanDay, diary: [DiaryEntry], calendar: Calendar = .current) -> [TimelineItem] {
        let expected = day.expected
        let items: [TimelineItem] = day.checks.map { .check($0, expected: expected) }
            + day.extras.map { .extra($0) }
            + diary.filter { calendar.isDate($0.startedAt, inSameDayAs: day.day) }.map { .diary($0) }
        return items.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
    }
}
