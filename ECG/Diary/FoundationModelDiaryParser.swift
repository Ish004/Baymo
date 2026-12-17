import Foundation
import FoundationModels
import os

/// Reads the parent's words with the on-device model. Signs and activity can only be our own values.
nonisolated struct FoundationModelDiaryParser: DiaryParser {
    @Generable
    struct GeneratedHighlight {
        @Guide(description: "A short quote copied exactly from the text.")
        var quote: String
        @Guide(description: "The sign this quote is about.", .anyOf(Symptom.allCases.map(\.rawValue)))
        var sign: String
    }

    @Generable
    struct Generated {
        @Guide(description: "Every sign the text mentions.", .element(.anyOf(Symptom.allCases.map(\.rawValue))))
        var signs: [String]
        @Guide(description: "What the child was doing, if said.", .anyOf(DiaryActivity.allCases.map(\.rawValue)))
        var activity: String?
        @Guide(description: "Hour of day (0 to 23) the sign started, if a clock time was said.")
        var startedAtHour: Int?
        @Guide(description: "Minute (0 to 59) the sign started, if a clock time was said.")
        var startedAtMinute: Int?
        @Guide(description: "How many minutes ago the sign started, if said as a time ago.")
        var startedMinutesAgo: Int?
        @Guide(description: "True if it is still happening, false if it stopped, nil if not said.")
        var isOngoing: Bool?
        @Guide(description: "Short quotes from the text, each with its sign.")
        var highlights: [GeneratedHighlight]
    }

    var calendar: Calendar = .current

    /// How long the parent waits for the model on "Reading what you said…". After that the keyword parser answers.
    static let timeLimit = Duration.seconds(3)

    /// The model's reading, or the keyword parser's when the model fails or takes longer than `timeLimit`.
    func parse(_ text: String, now: Date) async -> DiaryDraft {
        let calendar = calendar
        let read = await Self.first(within: Self.timeLimit) { () -> DiaryDraft? in
            let session = LanguageModelSession(instructions: Self.instructions)
            guard let response = try? await session.respond(to: text, generating: Generated.self) else { return nil }
            return Self.draft(from: response.content, text: text, now: now, calendar: calendar)
        }
        if let read { return read }
        return await KeywordDiaryParser(calendar: calendar).parse(text, now: now)
    }

    /// `work`'s value, or nil once `limit` has passed. Returns at the limit even if `work` doesn't stop when it is
    /// cancelled, so a slow model never keeps the parent waiting.
    private static func first<Value: Sendable>(
        within limit: Duration,
        _ work: @escaping @Sendable () async -> Value?
    ) async -> Value? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<Value?, Never>?>(initialState: continuation)
            let resume: @Sendable (Value?) -> Void = { value in
                pending.withLock { waiting in
                    let taken = waiting
                    waiting = nil
                    return taken
                }?.resume(returning: value)
            }
            let worker = Task { resume(await work()) }
            Task {
                try? await Task.sleep(for: limit)
                worker.cancel()
                resume(nil)
            }
        }
    }

    private static var instructions: String {
        """
        A parent describes a sign their child had with their heart. Read it and fill in the fields. \
        Never invent anything the parent did not say. \
        Signs: \(Symptom.allCases.map(\.rawValue).joined(separator: ", ")). \
        Activities: \(DiaryActivity.allCases.map(\.rawValue).joined(separator: ", ")).
        """
    }

    /// Drops values that aren't ours and quotes that aren't in `text`.
    static func draft(from generated: Generated, text: String, now: Date, calendar: Calendar) -> DiaryDraft {
        let signs = Set(generated.signs.compactMap(Symptom.init(rawValue:)))
        let highlights: [DiaryHighlight] = generated.highlights.compactMap { highlight in
            guard let sign = Symptom(rawValue: highlight.sign), signs.contains(sign),
                  !highlight.quote.isEmpty,
                  let range = text.range(of: highlight.quote, options: .caseInsensitive) else { return nil }
            return DiaryHighlight(quote: String(text[range]), sign: sign)
        }
        var startedAt: Date?
        if let hour = generated.startedAtHour, (0..<24).contains(hour) {
            let minute = generated.startedAtMinute ?? 0
            if (0..<60).contains(minute),
               let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now), date <= now {
                startedAt = date
            }
        } else if let ago = generated.startedMinutesAgo, ago >= 0 {
            startedAt = calendar.date(byAdding: .minute, value: -ago, to: now)
        }
        return DiaryDraft(
            signs: signs,
            startedAt: startedAt,
            isOngoing: generated.isOngoing,
            activity: generated.activity.flatMap(DiaryActivity.init(rawValue:)),
            highlights: highlights
        )
    }
}
