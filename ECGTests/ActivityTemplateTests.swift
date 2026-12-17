import Foundation
import Testing
@testable import ECG

struct ActivityTemplateTests {
    @Test @MainActor func customActivitiesPersistWithoutCreatingLoggedActivities() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "defaults.store")
        let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
        #expect(store.preferences.customActivities == nil)
        store.preferences.customActivities = ["School", "Run"]
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.preferences.customActivities == ["School", "Run"])
        #expect(reopened.diary.isEmpty)
        reopened.preferences.customActivities = []
        let empty = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(empty.preferences.customActivities == [])
        empty.deleteAllLocalData()
        #expect(empty.preferences.customActivities == nil)
    }

    @Test func legacyCustomActivitiesRemainAvailableWithoutDefaultEntries() throws {
        var preferences = AppPreferences()
        preferences.favoriteActivities = ["Wake up", "School", "Art class"]
        let restored = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(preferences))
        #expect(restored.savedCustomActivities == ["Art class"])
        preferences.customActivities = []
        #expect(preferences.savedCustomActivities.isEmpty)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    private func date(_ month: Int, _ day: Int, hour: Int = 8) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    @Test func repeatsOnlyOnMatchingDaysAndPreservesLocalTimeAcrossDST() {
        let daily = ActivityTemplate(title: "Breakfast", startsAt: date(3, 7), repetition: .init(frequency: .daily))
        #expect(daily.occurrence(on: date(3, 6), calendar: calendar) == nil)
        #expect(daily.occurrence(on: date(3, 8), calendar: calendar) == date(3, 8))
        let fortnightly = ActivityTemplate(title: "Swim", startsAt: date(3, 1), repetition: .init(frequency: .weekly, interval: 2))
        #expect(fortnightly.occurrence(on: date(3, 8), calendar: calendar) == nil)
        #expect(fortnightly.occurrence(on: date(3, 15), calendar: calendar) == date(3, 15))
        let monthly = ActivityTemplate(title: "Outing", startsAt: date(1, 31), repetition: .init(frequency: .monthly))
        #expect(monthly.occurrence(on: date(2, 28), calendar: calendar) == nil)
        #expect(monthly.occurrence(on: date(3, 31), calendar: calendar) == date(3, 31))
    }

    @Test func draftsRequireConfirmationAndSkippedDaysStaySkipped() throws {
        var template = ActivityTemplate(title: "School", startsAt: date(3, 1), repetition: .init(frequency: .daily))
        #expect(template.needsConfirmation(on: date(3, 2), entries: [], calendar: calendar))
        let entry = DiaryEntry(startedAt: date(3, 2), wasOngoing: false, loggedAt: date(3, 2, hour: 10), signs: [], text: "", isSpoken: false, highlights: [])
        template.confirmedOccurrences[entry.id] = entry.startedAt
        #expect(!template.needsConfirmation(on: date(3, 2), entries: [entry], calendar: calendar))
        #expect(template.needsConfirmation(on: date(3, 3), entries: [entry], calendar: calendar))
        template.skippedDays.append(date(3, 3))
        let restored = try JSONDecoder().decode(ActivityTemplate.self, from: JSONEncoder().encode(template))
        #expect(!restored.needsConfirmation(on: date(3, 3), entries: [entry], calendar: calendar))
        #expect(restored.duration == nil)
    }

    @Test @MainActor func templatesAndConfirmationsSurviveReopeningWithoutInventingDiaryEntries() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "repeat.store")
        let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
        var template = ActivityTemplate(title: "School", startsAt: date(3, 1), repetition: .init(frequency: .daily))
        store.preferences.activityTemplates = [template]
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.diary.isEmpty)
        #expect(reopened.preferences.activityTemplates == [template])
        let entry = DiaryEntry(startedAt: date(3, 2), wasOngoing: false, loggedAt: date(3, 2, hour: 10), signs: [], text: "", isSpoken: false, highlights: [], entryKind: .activity, activityTitle: "School")
        reopened.addDiaryEntry(entry)
        template.confirmedOccurrences[entry.id] = entry.startedAt
        reopened.preferences.activityTemplates = [template]
        let confirmed = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(confirmed.diary.count == 1)
        #expect(confirmed.preferences.activityTemplates?.first?.needsConfirmation(on: date(3, 2), entries: confirmed.diary, calendar: calendar) == false)
        confirmed.deleteAllLocalData()
        #expect(confirmed.preferences.activityTemplates == nil)
    }
}
