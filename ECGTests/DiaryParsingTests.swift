import Foundation
import Testing
@testable import ECG

struct DiaryParsingTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: hour, minute: minute))!
    }

    private var now: Date { date(12) }

    private func parse(_ text: String) async -> DiaryDraft {
        await KeywordDiaryParser(calendar: calendar).parse(text, now: now)
    }

    @Test func theSampleVoiceNote() async {
        let draft = await parse(DiaryParsers.sampleVoiceNote)
        #expect(draft.signs == [.racingHeart])
        #expect(draft.activity == .playingOrSport)
        #expect(draft.isOngoing == false)
        #expect(draft.highlights.contains(DiaryHighlight(quote: "beeping", sign: .racingHeart)))
    }

    @Test func fainted() async {
        let draft = await parse("Ish fainted after football an hour ago")
        #expect(draft.signs == [.fainted])
        #expect(draft.activity == .afterSport)
        #expect(draft.startedAt == date(11))
    }

    @Test func ongoingSigns() async {
        let draft = await parse("Chest hurts and short of breath right now")
        #expect(draft.signs == [.chestPain, .breathing])
        #expect(draft.isOngoing == true)
    }

    @Test func thisMorning() async {
        let draft = await parse("Woke up very tired this morning")
        #expect(draft.signs == [.tiresQuickly])
        #expect(draft.activity == .justWokeUp)
        #expect(draft.startedAt == date(9))
    }

    @Test func nothingToReport() async {
        let draft = await parse("nothing to report")
        #expect(draft == DiaryDraft(signs: [], startedAt: nil, isOngoing: nil, activity: nil, highlights: []))
    }

    @Test func aClockTimeAfterNowIsIgnored() async {
        #expect(await parse("it happened at 11").startedAt == date(11))
        #expect(await parse("it happened around 11:30").startedAt == date(11, 30))
        #expect(await parse("it will be at 13").startedAt == nil)
    }

    @Test func anAgoTimeBeatsAClockTime() async {
        #expect(await parse("It started around 10 minutes ago").startedAt == date(11, 50))
        #expect(await parse("around 2 hours ago").startedAt == date(10))
        #expect(await parse("around 20 minutes ago").startedAt == date(11, 40))
    }

    @Test func collapsingOrNotRespondingIsFainting() async {
        #expect(await parse("Ish collapsed in the playground").signs == [.fainted])
        #expect(await parse("Ish was unconscious for a moment").signs == [.fainted])
        #expect(await parse("Ish is not responding").signs == [.fainted])
    }

    @Test func shakingIsASeizure() async {
        #expect(await parse("Ish was shaking all over").signs == [.seizure])
    }

    @Test func clockTimesHonourAmAndPm() async {
        let parser = KeywordDiaryParser(calendar: calendar)
        let evening = date(18)
        #expect(await parser.parse("It started at 3 pm", now: evening).startedAt == date(15))
        #expect(await parser.parse("around 9am", now: evening).startedAt == date(9))
        #expect(await parser.parse("at 12 pm", now: evening).startedAt == date(12))
        #expect(await parser.parse("at 15", now: evening).startedAt == date(15))
        // 23:30 hasn't come yet.
        #expect(await parser.parse("at 11:30 p.m.", now: evening).startedAt == nil)
    }

    @Test func generatedValuesAreCleaned() {
        let generated = FoundationModelDiaryParser.Generated(
            signs: ["racingHeart", "blueLips"],
            activity: "flying",
            startedAtHour: nil,
            startedAtMinute: nil,
            startedMinutesAgo: nil,
            isOngoing: nil,
            highlights: [.init(quote: "not in text", sign: "racingHeart")]
        )
        let draft = FoundationModelDiaryParser.draft(from: generated, text: "the heart was fast", now: now, calendar: calendar)
        #expect(draft.signs == [.racingHeart])
        #expect(draft.activity == nil)
        #expect(draft.highlights.isEmpty)
    }

    @Test func applyDefaultsOngoingFromTheStart() {
        var note = NoteSignDraft(now: now)
        let draft = DiaryDraft(signs: [.fainted], startedAt: now.addingTimeInterval(-3 * 3600), isOngoing: nil, activity: nil, highlights: [])
        note.apply(draft, now: now)
        #expect(note.isOngoing == false)
        #expect(note.signs == [.fainted])
        #expect(note.isSpoken)
    }
}
