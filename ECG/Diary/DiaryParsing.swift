import Foundation
import FoundationModels

/// What was understood from the parent's words. Anything not said is nil or empty.
nonisolated struct DiaryDraft: Equatable, Sendable {
    var signs: Set<Symptom> = []
    var startedAt: Date?
    /// nil means the parent didn't say.
    var isOngoing: Bool?
    var activity: DiaryActivity?
    var highlights: [DiaryHighlight] = []
}

protocol DiaryParser: Sendable {
    func parse(_ text: String, now: Date) async -> DiaryDraft
}

/// Matches English words and phrases. Deterministic, and works without the on-device model. The lists are drafts.
nonisolated struct KeywordDiaryParser: DiaryParser {
    var calendar: Calendar = .current

    private static let signPhrases: [(Symptom, [String])] = [
        (.racingHeart, ["racing", "pounding", "beeping", "heart is fast", "heart was fast", "palpitation", "thumping"]),
        (.fainted, ["fainted", "passed out", "nearly fainted", "almost fainted", "very dizzy", "collapsed", "unconscious", "not responding", "unresponsive"]),
        (.suddenlyWeak, ["suddenly weak", "floppy", "limp"]),
        (.chestPain, ["chest hurts", "chest pain", "chest ache"]),
        (.breathing, ["breathless", "short of breath", "out of breath", "hard to breathe", "breathing fast"]),
        (.seizure, ["seizure", "a fit", "jerking", "shaking", "convulsion"]),
        (.tiresQuickly, ["tired", "exhausted", "no energy"]),
        (.fever, ["fever", "temperature"]),
        (.worried, ["worried"]),
    ]

    /// In order: the first activity with a match wins.
    private static let activityPhrases: [(DiaryActivity, [String])] = [
        (.afterSport, ["after pe", "after sport", "after football", "after running"]),
        (.playingOrSport, ["at pe", "playing", "football", "sport", "running"]),
        (.atSchool, ["at school", "in class"]),
        (.justWokeUp, ["woke up", "waking"]),
        (.goingToSleep, ["going to sleep", "bedtime", "before bed"]),
        (.eating, ["breakfast", "lunch", "dinner", "eating"]),
        (.resting, ["resting", "watching tv", "reading"]),
    ]

    private static let ongoingPhrases = ["right now", "still", "is happening"]
    private static let overPhrases = ["stopped", "went away", "is over", "better now"]

    /// Draft, ask RSAB. "This morning" means this time.
    private static let morningHour = 9

    func parse(_ text: String, now: Date) async -> DiaryDraft {
        var draft = DiaryDraft()
        for (sign, phrases) in Self.signPhrases {
            var taken: [Range<String.Index>] = []
            for phrase in phrases.sorted(by: { $0.count > $1.count }) {
                for range in Self.matches(of: phrase, in: text) where !taken.contains(where: { $0.overlaps(range) }) {
                    taken.append(range)
                    draft.signs.insert(sign)
                    draft.highlights.append(DiaryHighlight(quote: String(text[range]), sign: sign))
                }
            }
        }
        draft.activity = Self.activityPhrases.first { _, phrases in
            phrases.contains { !Self.matches(of: $0, in: text).isEmpty }
        }?.0
        if Self.ongoingPhrases.contains(where: { !Self.matches(of: $0, in: text).isEmpty }) {
            draft.isOngoing = true
        } else if Self.overPhrases.contains(where: { !Self.matches(of: $0, in: text).isEmpty }) {
            draft.isOngoing = false
        }
        draft.startedAt = startTime(in: text, now: now)
        return draft
    }

    private func startTime(in text: String, now: Date) -> Date? {
        let lower = text.lowercased()
        if let match = lower.firstMatch(of: /\b(\d+)\s+minutes?\s+ago\b/), let n = Int(match.1) {
            return calendar.date(byAdding: .minute, value: -n, to: now)
        }
        if lower.contains(/\ban\s+hour\s+ago\b/) {
            return calendar.date(byAdding: .hour, value: -1, to: now)
        }
        if let match = lower.firstMatch(of: /\b(\d+)\s+hours?\s+ago\b/), let n = Int(match.1) {
            return calendar.date(byAdding: .hour, value: -n, to: now)
        }
        // "at 11", "around 11:30", "at 3 pm", "at 9a.m.".
        if let match = lower.firstMatch(of: /\b(?:at|around)\s+(\d{1,2})(?::(\d{2}))?(?!\d)(?:\s*([ap])\.?m\b)?/),
           let hour = Self.hour(match.1, halfOfDay: match.3) {
            let minute = match.2.flatMap { Int($0) } ?? 0
            guard minute < 60 else { return nil }
            return time(hour: hour, minute: minute, now: now)
        }
        if lower.contains("this morning") {
            return time(hour: Self.morningHour, minute: 0, now: now)
        }
        return nil
    }

    /// The hour on a 24-hour clock: "3" with "p" is 15, "12" with "a" is 0. Nil when it isn't a time of day.
    private static func hour(_ digits: Substring, halfOfDay: Substring?) -> Int? {
        guard let hour = Int(digits) else { return nil }
        guard let halfOfDay else { return hour < 24 ? hour : nil }
        guard (1...12).contains(hour) else { return nil }
        return hour % 12 + (halfOfDay == "p" ? 12 : 0)
    }

    /// That time today, or nil if it hasn't come yet.
    private func time(hour: Int, minute: Int, now: Date) -> Date? {
        guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now), date <= now else { return nil }
        return date
    }

    /// Each place `phrase` starts a word in `text`, ignoring case, as it is written in `text`.
    private static func matches(of phrase: String, in text: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var from = text.startIndex
        while from < text.endIndex,
              let range = text.range(of: phrase, options: .caseInsensitive, range: from..<text.endIndex) {
            let startsWord = range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isLetter
            let rest = text[range.upperBound...]
            let endsWord: Bool
            if let next = rest.first, next.isLetter {
                // A plural "s" still counts, as in "palpitations".
                endsWord = next.lowercased() == "s" && !(rest.dropFirst().first?.isLetter ?? false)
            } else {
                endsWord = true
            }
            if startsWord && endsWord { result.append(range) }
            from = range.upperBound
        }
        return result
    }
}

extension NoteSignDraft {
    /// Fills the form from `draft`. Leaves `text` to the caller.
    /// Signs already ticked stay ticked: what was heard is added to them, so an emergency sign is never dropped.
    /// `presetStart`, when the flow opened on a start that isn't now, stays the start when none was said, and
    /// then decides whether it's still happening: a past day starts on "No, it's over".
    mutating func apply(_ draft: DiaryDraft, now: Date, presetStart: Date? = nil) {
        signs.formUnion(draft.signs)
        highlights = draft.highlights.filter { signs.contains($0.sign) }
        activity = draft.activity ?? activity
        let start = draft.startedAt ?? presetStart
        startedAt = start ?? now
        isOngoing = draft.isOngoing ?? Self.ongoingDefault(startedAt: start, now: now)
        isSpoken = true
    }

    /// The "now" a spoken note is read against. On a past day it is that day's last second, so a clock time such as
    /// "at 11" or "this morning" falls on that day. Otherwise it is `now`.
    static func parsingNow(presetStart: Date?, now: Date, calendar: Calendar = .current) -> Date {
        guard let presetStart, presetStart < calendar.startOfDay(for: now),
              let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: presetStart))
        else { return now }
        return nextDay.addingTimeInterval(-1)
    }
}

enum DiaryParsers {
    static let sampleVoiceNote = sampleVoiceNote(childName: "My child")

    static func sampleVoiceNote(childName: String) -> String {
        "At PE \(childName) said the heart was beeping and had to sit down. It stopped after a few minutes."
    }

    /// The on-device model when it is ready and speaks English, else keywords.
    static func best() -> any DiaryParser {
        let model = SystemLanguageModel.default
        if model.isAvailable, model.supportsLocale(Locale(identifier: "en_US")) {
            return FoundationModelDiaryParser()
        }
        return KeywordDiaryParser()
    }
}
