import Foundation
import Testing
@testable import ECG

struct JournalVoiceTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    private var day: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 15))! }

    @Test func separatesActivitiesWithoutClassifyingSymptoms() {
        let drafts = JournalVoiceDraft.activities(in: "Medicine at 6:00 AM. Lunch at 12:30 PM. Play from 15:00 to 16:00. Felt dizzy afterwards.", on: day, calendar: calendar)
        #expect(drafts.map(\.title) == ["Medicine", "Lunch", "Play"])
        #expect(calendar.component(.hour, from: drafts[1].startedAt!) == 12)
        #expect(calendar.component(.minute, from: drafts[1].startedAt!) == 30)
        let entries = drafts.compactMap { $0.entry(loggedAt: day.addingTimeInterval(86400)) }
        #expect(entries.count == 3)
        #expect(entries.allSatisfy { $0.kind == .activity && $0.signs.isEmpty && $0.highlights.isEmpty })
        #expect(entries.last?.text.contains("dizzy") == true)
        #expect(calendar.component(.hour, from: entries.last!.endedAt!) == 16)
    }

    @Test func ambiguousTimesAndDosesDoNotBlockSaving() {
        let drafts = JournalVoiceDraft.activities(in: "Medicine 5 mg at eight. Lunch at 12:30. Played for 20 minutes.", on: day, calendar: calendar)
        #expect(drafts.count == 3)
        #expect(drafts.allSatisfy { $0.startedAt == nil })
        let now = day.addingTimeInterval(86400 + 3600)
        let entries = drafts.compactMap { $0.entry(loggedAt: now, on: day, calendar: calendar) }
        #expect(entries.count == 3)
        #expect(entries.allSatisfy { calendar.isDate($0.startedAt, inSameDayAs: day) })
        #expect(entries.allSatisfy { calendar.component(.hour, from: $0.startedAt) == 1 })
    }

    @Test func activitiesWithoutEndTimeCanBeSavedAndRestored() throws {
        let loggedAt = day.addingTimeInterval(86400)
        let parsed = JournalVoiceDraft.activities(in: "Breakfast at 7:00 AM.", on: day, calendar: calendar)[0]
        let saved = try #require(parsed.entry(loggedAt: loggedAt))
        #expect(saved.endedAt == nil)
        let restored = try JSONDecoder().decode(DiaryEntry.self, from: JSONEncoder().encode(saved))
        #expect(restored.endedAt == nil)
        #expect(restored.startedAt == saved.startedAt)

        var custom = JournalActivityDraft(title: "Drawing with grandma", startedAt: day, endedAt: day.addingTimeInterval(3600), note: "")
        custom.endedAt = nil
        let customEntry = try #require(custom.entry(loggedAt: loggedAt))
        #expect(customEntry.activityTitle == "Drawing with grandma")
        #expect(customEntry.endedAt == nil)
    }

    @Test @MainActor func emptyActivityCanBePersistedWithoutLosingExistingEntries() throws {
        let database = ECGDatabase.inMemory()
        let blank = JournalActivityDraft(title: "  ", startedAt: nil, endedAt: nil, note: "")
        let now = day.addingTimeInterval(40000)
        let first = try #require(blank.entry(loggedAt: now))
        let second = try #require(blank.entry(loggedAt: now))
        #expect(first.activityTitle == "Activity")
        #expect(first.startedAt == now)
        #expect(first.endedAt == nil)
        try database.insertDiary(first)
        try database.insertDiary(second)
        let loaded = try database.loadDiary()
        #expect(loaded.count == 2)
        #expect(Set(loaded.map(\.id)) == Set([first.id, second.id]))
    }

    @Test func enteredTimesArePreservedWithoutBlocking() {
        let overnight = JournalVoiceDraft.activities(in: "Sleep from 8:00 PM to 6:00 AM.", on: day, calendar: calendar)[0]
        #expect(overnight.entry(loggedAt: day.addingTimeInterval(86400))?.endedAt == overnight.endedAt)
        let future = JournalVoiceDraft.activities(in: "Lunch at 1:00 PM.", on: day, calendar: calendar)[0]
        #expect(future.entry(loggedAt: day.addingTimeInterval(3600))?.startedAt == future.startedAt)
        #expect(JournalVoiceDraft.activities(in: "A quiet day at home", on: day, calendar: calendar).isEmpty)
    }
}

struct DayCompletionTests {
    private func slot(_ state: SlotState) -> DaySlot { DaySlot(time: .now, state: state, partOfDay: .morning) }
    @Test func calendarSummarySeparatesCompletionFromChanges() {
        let saved = slot(.done(changed: false, entryID: UUID()))
        #expect(DayCompletionState.summarize(slots: [saved, slot(.next)], extras: [], future: false) == .partial)
        #expect(DayCompletionState.summarize(slots: [saved, saved], extras: [], future: false) == .complete)
        #expect(DayCompletionState.summarize(slots: [slot(.missed)], extras: [], future: false) == .missed)
        #expect(DayCompletionState.summarize(slots: [], extras: [], future: false) == .none)
        #expect(DayCompletionState.summarize(slots: [slot(.missed)], extras: [], future: true) == .none)
        #expect(DayCompletionState.summarize(slots: [saved], extras: [slot(.done(changed: true, entryID: UUID()))], future: false) == .changed)
    }
}
