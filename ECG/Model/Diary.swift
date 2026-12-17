import Foundation

/// What the child was doing when a sign started.
nonisolated enum DiaryActivity: String, CaseIterable, Identifiable, Sendable, Codable {
    case resting
    case justWokeUp
    case atSchool
    case playingOrSport
    case afterSport
    case eating
    case goingToSleep
    case somethingElse

    var id: Self { self }

    var title: String {
        switch self {
        case .resting: String(localized: "Resting")
        case .justWokeUp: String(localized: "Just woke up")
        case .atSchool: String(localized: "At school")
        case .playingOrSport: String(localized: "Playing or sport")
        case .afterSport: String(localized: "After sport")
        case .eating: String(localized: "Eating")
        case .goingToSleep: String(localized: "Going to sleep")
        case .somethingElse: String(localized: "Something else")
        }
    }

    /// For a line after the time, as in "11:20 · at school".
    var phrase: String {
        switch self {
        case .resting: String(localized: "resting")
        case .justWokeUp: String(localized: "just woke up")
        case .atSchool: String(localized: "at school")
        case .playingOrSport: String(localized: "playing or sport")
        case .afterSport: String(localized: "after sport")
        case .eating: String(localized: "eating")
        case .goingToSleep: String(localized: "going to sleep")
        case .somethingElse: String(localized: "something else")
        }
    }

    var symbol: String {
        switch self {
        case .resting: "sofa.fill"
        case .justWokeUp: "sunrise.fill"
        case .atSchool: "backpack.fill"
        case .playingOrSport: "soccerball"
        case .afterSport: "figure.cooldown"
        case .eating: "fork.knife"
        case .goingToSleep: "bed.double.fill"
        case .somethingElse: "ellipsis.circle"
        }
    }
}

/// A quote from the parent's words and the sign it led to.
nonisolated struct DiaryHighlight: Equatable, Sendable, Codable {
    var quote: String
    var sign: Symptom
}

/// A sign the parent noted, with when it started and what the child was doing.
nonisolated struct DiaryEntry: Identifiable, Equatable, Sendable, Codable {
    var id = UUID()
    /// When the sign started.
    var startedAt: Date
    /// The parent said it was still happening when they noted it.
    var wasOngoing: Bool
    var loggedAt: Date
    var signs: Set<Symptom>
    /// What the child was doing.
    var activity: DiaryActivity?
    /// The parent's words, typed or spoken. Empty if none.
    var text: String
    var isSpoken: Bool
    var highlights: [DiaryHighlight]
    /// The recording made during this sign, if any.
    var recordingID: UUID?
    /// The medicine the parent gave, as they wrote it. Empty if none.
    var medicine: String = ""
    var entryKind: DiaryEntryKind?
    var activityTitle: String = ""
    var endedAt: Date?

    var kind: DiaryEntryKind { entryKind ?? (signs.isEmpty ? .journal : .symptom) }

    /// The signs in list order.
    var orderedSigns: [Symptom] {
        Symptom.allCases.filter(signs.contains)
    }

    /// Distinct medicines from earlier entries, most recently noted first, up to `limit`. Same name in another case counts once.
    static func medicineSuggestions(from diary: [DiaryEntry], limit: Int = 4) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for entry in diary.sorted(by: { $0.loggedAt > $1.loggedAt }) {
            let medicine = entry.medicine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !medicine.isEmpty, seen.insert(medicine.lowercased()).inserted else { continue }
            result.append(medicine)
            if result.count == limit { break }
        }
        return result
    }

    /// The signs by name, or "Note" for an entry that only has words.
    var title: String {
        if !activityTitle.isEmpty { return activityTitle }
        return signs.isEmpty ? String(localized: "Journal note") : orderedSigns.map(\.shortTitle).joined(separator: ", ")
    }

    /// Each highlight found again in `text`, ignoring case: its first match. A quote that isn't there is skipped.
    func highlightRanges() -> [(range: Range<String.Index>, sign: Symptom)] {
        highlights.compactMap { highlight in
            guard !highlight.quote.isEmpty,
                  let range = text.range(of: highlight.quote, options: .caseInsensitive) else { return nil }
            return (range, highlight.sign)
        }
    }
}

/// What the parent has filled in so far while noting a sign. Nothing is saved until `entry(loggedAt:)`.
nonisolated struct NoteSignDraft: Equatable {
    var signs: Set<Symptom> = []
    var isOngoing = true
    var startedAt: Date
    var activity: DiaryActivity?
    var text = ""
    var isSpoken = false
    var highlights: [DiaryHighlight] = []
    var medicine = ""

    /// Draft, ask RSAB. A sign that started at most this long ago counts as still happening when nobody said.
    static let stillHappeningWithin: TimeInterval = 60 * 60

    init(now: Date) {
        startedAt = now
    }

    /// Whether to start on "Yes, right now": when no start was given, or it was within the last hour.
    static func ongoingDefault(startedAt: Date?, now: Date) -> Bool {
        guard let startedAt else { return true }
        return now.timeIntervalSince(startedAt) <= stillHappeningWithin
    }

    /// Save needs a sign, a note or a medicine: any one is enough.
    var canSave: Bool {
        !signs.isEmpty
            || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !medicine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Picks `sign`, or unpicks it with its highlights.
    mutating func toggle(_ sign: Symptom) {
        if signs.contains(sign) {
            signs.remove(sign)
            highlights.removeAll { $0.sign == sign }
        } else {
            signs.insert(sign)
        }
    }

    func entry(loggedAt: Date) -> DiaryEntry {
        DiaryEntry(
            startedAt: startedAt,
            wasOngoing: isOngoing,
            loggedAt: loggedAt,
            signs: signs,
            activity: activity,
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            isSpoken: isSpoken,
            highlights: highlights.filter { signs.contains($0.sign) },
            recordingID: nil,
            medicine: medicine.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}

/// What follows saving a noted sign.
nonisolated enum AfterSaveRoute: Equatable {
    /// Still happening, with an emergency sign: Emergency help, and no recording.
    case emergency
    /// Still happening: a recording now helps the doctor most. `callTeam` when a sign needs the care team.
    case offerRecording(callTeam: Bool)
    /// It's over: back to where the parent started.
    case done

    static func route(for entry: DiaryEntry) -> AfterSaveRoute {
        // A note with no signs has nothing to recommend.
        guard entry.wasOngoing, !entry.signs.isEmpty else { return .done }
        if entry.signs.contains(where: { $0.tier == .emergency }) { return .emergency }
        return .offerRecording(callTeam: entry.signs.contains { $0.tier == .contactTeam })
    }
}
