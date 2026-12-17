import Foundation

/// Suggestions only. Unknown or ambiguous times stay empty for the parent to confirm.
/// Journal extraction never invokes the symptom parser or creates medical classifications.
nonisolated struct JournalActivityDraft: Identifiable, Equatable {
    var id = UUID()
    var title: String
    var startedAt: Date?
    var endedAt: Date?
    var note: String

    /// Times and title are optional; an incomplete suggestion must never block the journal.
    func entry(loggedAt: Date, on day: Date? = nil, calendar: Calendar = .current) -> DiaryEntry? {
        let start = startedAt ?? Self.defaultStart(on: day ?? loggedAt, now: loggedAt, calendar: calendar)
        var entry = DiaryEntry(startedAt: start, wasOngoing: false, loggedAt: loggedAt,
                               signs: [], text: note, isSpoken: true, highlights: [])
        entry.entryKind = .activity
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.activityTitle = name.isEmpty ? String(localized: "Activity") : name
        entry.endedAt = endedAt
        return entry
    }

    static func defaultStart(on day: Date, now: Date = .now, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second], from: now)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0,
                             second: time.second ?? 0, of: day) ?? day
    }

}

nonisolated enum JournalVoiceDraft {
    static let sample = "Medicine at 6:00 AM. Breakfast at 7:00 AM. Play from 7:30 AM to 8:00 AM."

    static func activities(in transcript: String, on day: Date, calendar: Calendar = .current) -> [JournalActivityDraft] {
        let pattern = #"\b(medicine|medication|breakfast|lunch|dinner|meal|nap|napped|sleep|slept|swimming|swam|football|sport|play|played|school|woke up)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let source = transcript as NSString
        let matches = regex.matches(in: transcript, range: NSRange(location: 0, length: source.length))
        return matches.enumerated().map { index, match in
            let end = index + 1 < matches.count ? matches[index + 1].range.location : source.length
            let clause = source.substring(with: NSRange(location: match.range.location, length: end - match.range.location))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let word = source.substring(with: match.range).lowercased()
            let title: String
            switch word {
            case "medicine", "medication": title = "Medicine"
            case "nap", "napped": title = "Nap"
            case "sleep", "slept": title = "Sleep"
            case "swimming", "swam": title = "Swimming"
            case "play", "played": title = "Play"
            case "woke up": title = "Wake up"
            default: title = word.capitalized
            }
            let times = explicitTimes(in: clause, on: day, calendar: calendar)
            // Overnight/ambiguous ranges need manual date confirmation; never silently shift the day.
            let start = times.first
            let endTime = times.count > 1 ? times[1] : nil
            return JournalActivityDraft(title: title, startedAt: start, endedAt: endTime, note: clause)
        }
    }

    private static func explicitTimes(in text: String, on day: Date, calendar: Calendar) -> [Date] {
        let pattern = #"\b(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)?\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { match in
            guard var hour = Int(source.substring(with: match.range(at: 1))) else { return nil }
            let minuteRange = match.range(at: 2), periodRange = match.range(at: 3)
            let minute = minuteRange.location == NSNotFound ? 0 : Int(source.substring(with: minuteRange)) ?? -1
            let period = periodRange.location == NSNotFound ? "" : source.substring(with: periodRange).lowercased()
            // Bare numbers could be doses, durations or ambiguous morning/evening times.
            guard minute >= 0, minute < 60, !period.isEmpty || (minuteRange.location != NSNotFound && (hour == 0 || hour > 12)) else { return nil }
            if !period.isEmpty {
                guard (1...12).contains(hour) else { return nil }
                hour = hour % 12 + (period.hasPrefix("p") ? 12 : 0)
            }
            guard (0...23).contains(hour) else { return nil }
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        }
    }
}
