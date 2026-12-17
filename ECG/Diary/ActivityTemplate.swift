import Foundation

/// A recurring suggestion, never evidence that an activity actually happened.
nonisolated struct ActivityRepeat: Codable, Equatable, Sendable {
    enum Frequency: String, Codable, CaseIterable, Identifiable, Sendable {
        case daily, weekly, monthly, yearly
        var id: Self { self }
        var component: Calendar.Component {
            switch self { case .daily: .day; case .weekly: .weekOfYear; case .monthly: .month; case .yearly: .year }
        }
        var title: String {
            switch self { case .daily: "Daily"; case .weekly: "Weekly"; case .monthly: "Monthly"; case .yearly: "Yearly" }
        }
        func unit(for count: Int) -> String {
            let singular = switch self { case .daily: "day"; case .weekly: "week"; case .monthly: "month"; case .yearly: "year" }
            return count == 1 ? singular : singular + "s"
        }
    }
    var frequency: Frequency
    var interval = 1
    var title: String {
        if frequency == .weekly && interval == 2 { return "Every 2 weeks" }
        if interval > 1 { return "Every \(interval) \(frequency.unit(for: interval))" }
        switch frequency { case .daily: return "Every day"; case .weekly: return "Every week"; case .monthly: return "Every month"; case .yearly: return "Every year" }
    }
}

nonisolated struct ActivityTemplate: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var title: String
    var startsAt: Date
    /// Optional elapsed duration. Notes and symptoms are deliberately never repeated.
    var duration: TimeInterval?
    var repetition: ActivityRepeat
    var skippedDays: [Date] = []
    var confirmedOccurrences: [UUID: Date] = [:]

    func occurrence(on day: Date, calendar: Calendar = .current) -> Date? {
        let anchor = calendar.startOfDay(for: startsAt)
        let target = calendar.startOfDay(for: day)
        guard target >= anchor, repetition.interval > 0,
              !skippedDays.contains(where: { calendar.isDate($0, inSameDayAs: target) }) else { return nil }
        // Calendar.date(byAdding:) clamps Jan 31 to Feb 28. A draft scheduled
        // for the 31st should instead wait for a month that contains that day.
        if repetition.frequency == .monthly || repetition.frequency == .yearly {
            guard calendar.component(.day, from: target) == calendar.component(.day, from: anchor) else { return nil }
        }
        if repetition.frequency == .yearly {
            guard calendar.component(.month, from: target) == calendar.component(.month, from: anchor) else { return nil }
        }
        let component = repetition.frequency.component
        let distance = calendar.dateComponents([component], from: anchor, to: target).value(for: component) ?? 0
        guard distance % repetition.interval == 0,
              let occurrenceDay = calendar.date(byAdding: component, value: distance, to: anchor),
              calendar.isDate(occurrenceDay, inSameDayAs: target) else { return nil }
        let time = calendar.dateComponents([.hour, .minute], from: startsAt)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: target)
    }

    func needsConfirmation(on day: Date, entries: [DiaryEntry], calendar: Calendar = .current) -> Bool {
        occurrence(on: day, calendar: calendar) != nil && !entries.contains {
            confirmedOccurrences[$0.id].map { calendar.isDate($0, inSameDayAs: day) } == true
        }
    }
}
