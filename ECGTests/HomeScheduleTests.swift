import Foundation
import Testing
@testable import ECG

/// The check Home offers: the one that is due, otherwise the next one.
@MainActor
struct HomeScheduleTests {
    private func today(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now)!
    }

    /// The demo with a plan of set times from today: 08:00 and 18:00. Its recordings are from earlier days.
    private func store() -> DemoStore {
        let store = DemoStore()
        store.adoptPlan(RecordingPlan(
            effectiveFrom: .now,
            until: Calendar.current.date(byAdding: .day, value: 14, to: today(0))!,
            days: .everyDay,
            perDay: 2,
            timing: .setTimes([today(8), today(18)]),
            durationMinutes: 5,
            position: .lyingOnBack
        ))
        return store
    }

    @Test func aDueCheckIsTheOneAtHand() {
        let store = store()
        #expect(store.isRecordingDue(at: today(8, 10)))
        #expect(store.checkTime(at: today(8, 10)) == today(8))
        #expect(store.checkTime(at: today(18, 20)) == today(18))
    }

    @Test func otherwiseItIsTheNextScheduledTime() {
        let store = store()
        #expect(store.checkTime(at: today(13)) == today(18))
        let tomorrowMorning = Calendar.current.date(byAdding: .day, value: 1, to: today(8))
        #expect(store.checkTime(at: today(20, 30)) == tomorrowMorning)
    }

    /// Until it would be missed, a late check is still the one at hand.
    @Test func aLateCheckIsStillOpen() {
        let store = store()
        #expect(store.checkTime(at: today(19, 30)) == today(18))
        #expect(store.openCheck(at: today(19, 30))?.partOfDay == .evening)
    }

    @Test func anyOtherTimeRecordsAnExtraOne() {
        let store = store()
        #expect(store.openCheck(at: today(13)) == nil)
        #expect(store.openCheck(at: today(17, 10))?.partOfDay == .evening)
    }

    @Test func aCheckDoneEarlyIsNotOfferedAgain() {
        let store = store()
        store.save(DemoData.entry(status: .noChange, date: today(17, 10), duration: 30, baselineHeartRate: 104), recording: nil)
        let tomorrowMorning = Calendar.current.date(byAdding: .day, value: 1, to: today(8))
        #expect(store.checkTime(at: today(17, 15)) == tomorrowMorning)
    }

    @Test func aSnoozedCheckIsTheOneAtHand() {
        let store = store()
        store.snoozedUntil = today(18, 15)
        #expect(store.checkTime(at: today(18, 5)) == today(18))
    }

    /// The demo plan and its history start 14 days ago, two weeks before this one.
    @Test func theWeekStripGoesBackToTheFirstRecording() {
        let weeks = DemoStore().weeks()
        #expect(weeks.count == 3)
        #expect(weeks[0].days.contains { Calendar.current.isDate($0.day, inSameDayAs: DemoData.lastVisit) })
        #expect(weeks[1].days.allSatisfy { $0.slots.count == 2 })
        #expect(weeks[2].days.contains { Calendar.current.isDateInToday($0.day) })
        #expect(DemoStore(start: .firstVisit).weeks().count == 1)
    }

    @Test func partOfDayNamesTheCheck() {
        #expect(PartOfDay.morning.checkTitle == "Morning check")
        #expect(PartOfDay.evening.startTitle == "Start evening check")
    }

    @Test func homeAlwaysKeepsECGProminent() {
        let store = store()
        #expect(store.homeAction(at: today(8, 10)) == .recording)
        #expect(store.homeAction(at: today(13)) == .recording)
        #expect(store.homeAction(at: today(18, 55)) == .recording)
        #expect(store.homeAction(at: today(21)) == .recording)
    }

    @Test func snoozingKeepsTheECGEntryPoint() {
        let store = store()
        store.snoozedUntil = today(18, 30)
        #expect(store.homeAction(at: today(18, 10)) == .recording)
        #expect(store.homeAction(at: today(18, 30)) == .recording)
    }

    @Test func aSavedNoteDoesNotReplaceTheECGHero() {
        let store = store()
        var note = NoteSignDraft(now: today(20))
        note.signs = [.tiresQuickly]
        note.text = "After playing"
        store.addDiaryEntry(note.entry(loggedAt: today(20)))
        #expect(!store.hasJournalNote(on: today(21)))
        #expect(store.homeAction(at: today(21)) == .recording)
        note.signs = []
        store.addDiaryEntry(note.entry(loggedAt: today(20, 30)))
        #expect(store.hasJournalNote(on: today(21)))
        #expect(store.homeAction(at: today(21)) == .recording)
    }

    @Test func yesterdaysNoteDoesNotCountAsTodaysJournal() {
        let store = store()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today(21))!
        var note = NoteSignDraft(now: yesterday)
        note.text = "A quiet day"
        store.addDiaryEntry(note.entry(loggedAt: yesterday))
        #expect(store.homeAction(at: today(21)) == .recording)
        #expect(!store.hasJournalNote(on: today(21)))
    }

    @Test func atRestPlanUsesReminderWithoutInventingAFixedRecordingTime() {
        let store = store()
        var plan = store.plan
        plan.timing = .atRest
        store.adoptPlan(plan)
        store.reminderTimes = [today(8), today(18)]
        #expect(store.homeAction(at: today(7)) == .recording)
        #expect(store.homeAction(at: today(8, 10)) == .recording)
        store.save(DemoData.entry(status: .noChange, date: today(8, 10), duration: 30, baselineHeartRate: 104), recording: nil)
        #expect(store.homeAction(at: today(13)) == .recording)
        store.save(DemoData.entry(status: .noChange, date: today(18), duration: 30, baselineHeartRate: 104), recording: nil)
        #expect(store.homeAction(at: today(21)) == .recording)
    }


    @Test func completionRequiresSavedChecksNotJustPassingTheirTimes() {
        let store = store()
        #expect(!store.homeChecksComplete(at: today(23)))
        store.save(DemoData.entry(status: .notAnalyzed, date: today(8), duration: 30, baselineHeartRate: 104), recording: nil)
        #expect(!store.homeChecksComplete(at: today(21)))
        store.save(DemoData.entry(status: .notAnalyzed, date: today(18), duration: 30, baselineHeartRate: 104), recording: nil)
        #expect(store.homeChecksComplete(at: today(21)))
        #expect(store.homeAction(at: today(21)) == .recording)
    }

    @Test func journalBannerIsEveningOnlyAndDismissedForThatDay() {
        let store = store()
        #expect(!store.showsJournalBanner(at: today(13)))
        #expect(store.showsJournalBanner(at: today(21)))
        store.preferences.journalBannerDismissedOn = today(21)
        #expect(!store.showsJournalBanner(at: today(22)))
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today(21))!
        #expect(store.showsJournalBanner(at: tomorrow))
    }

    @Test func historyIncludesCalendarDatesWithoutAdvancingTheStatusClock() {
        let store = store()
        let future = Calendar.current.date(byAdding: .day, value: 40, to: today(0))!
        let weeks = store.weeks(at: today(7), including: future)
        #expect(weeks.last!.days.contains { Calendar.current.isDate($0.day, inSameDayAs: future) })
        let current = weeks.flatMap(\.days).first { Calendar.current.isDate($0.day, inSameDayAs: today(7)) }!
        #expect(current.slots.allSatisfy { $0.state == .next || $0.state == .upcoming })
        let past = Calendar.current.date(byAdding: .day, value: -90, to: today(0))!
        #expect(store.weeks(at: today(7), including: past).first!.days.contains {
            Calendar.current.isDate($0.day, inSameDayAs: past)
        })
    }

}
