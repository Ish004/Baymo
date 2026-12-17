import XCTest

final class JournalAuditUITests: XCTestCase {
    @MainActor
    func testActivityUsesSameEditorAndConfirmsDeletionFromBothLists() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipSetup", "-sampleActivityTemplate"]
        app.launch()
        app.buttons["home.journal"].tap()
        let done = app.buttons["journal.close"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        // Done in the bar at the top; the add actions own the bottom.
        XCTAssertLessThan(done.frame.midY, app.frame.height * 0.25)
        XCTAssertGreaterThan(app.buttons["journal.addActivity"].frame.midY, app.frame.height * 0.75)
        app.buttons["journal.addActivity"].tap()
        app.buttons["activityChoice.Breakfast"].tap()
        app.buttons["activity.save"].tap()
        app.buttons["activityChoices.done"].tap()
        let activity = app.buttons["journal.activity.Breakfast"]
        // A tap opens the same detail sheet as symptoms: the activity as the title, its time, its note, and Edit.
        activity.tap()
        let edit = app.buttons["diary.detail.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No notes added"].exists)
        XCTAssertTrue(app.buttons["diary.detail.close"].exists)
        attach(app, "Journal — saved activity")
        edit.tap()
        let save = app.navigationBars.buttons["activity.save"]
        let delete = app.buttons["activity.delete"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(delete.frame.minY, save.frame.maxY)
        delete.tap()
        let alert = app.alerts["Delete this activity?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        save.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        app.buttons["diary.detail.close"].tap()
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        attach(app, "Journal — activities")
        done.tap()
        app.tabButton("tab.history").tap()
        let row = app.buttons.matching(identifier: "history.diaryRow").containing(.staticText, identifier: "Breakfast").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let detailDelete = app.buttons["diary.detail.delete"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertTrue(detailDelete.isHittable)
        attach(app, "History — saved activity")
        detailDelete.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Delete Activity"].tap()
        XCTAssertTrue(row.wait(for: \.exists, toEqual: false, timeout: 5))
        app.tabButton("tab.today").tap()
        app.buttons["home.journal"].tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertFalse(activity.exists)
    }

    @MainActor
    func testCustomActivityPersistsWithoutDefaultEntries() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-persistentUITesting", "-resetTestData", "-sampleActivityTemplate"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        XCTAssertFalse(app.buttons["journal.more"].exists)
        XCTAssertFalse(app.staticTexts["Quick activities"].exists)
        let add = app.buttons["journal.addActivity"]
        XCTAssertTrue(add.isHittable)
        // Add Activity and Say It Instead sit together at the bottom, Add Activity first.
        XCTAssertGreaterThanOrEqual(add.frame.height, 44)
        XCTAssertLessThanOrEqual(add.frame.maxY, app.buttons["journal.speak"].frame.minY)
        attach(app, "Daily activity — journal")
        app.buttons["journal.addActivity"].tap()
        app.buttons["activityChoice.Breakfast"].tap()
        XCTAssertTrue(app.buttons["activity.save"].waitForExistence(timeout: 5))
        attach(app, "Daily activity — log breakfast")
        app.buttons["activity.save"].tap()
        XCTAssertTrue(app.buttons["activityChoices.done"].waitForExistence(timeout: 5))
        attach(app, "Daily activity — catalog")
        app.buttons["journal.customActivity"].tap()
        let title = app.textFields["activity.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Art class")
        app.buttons["activity.addCustom"].tap()
        XCTAssertTrue(app.buttons["activity.save"].waitForExistence(timeout: 5))
        app.buttons["activity.save"].tap()
        XCTAssertTrue(app.buttons["activityChoices.done"].waitForExistence(timeout: 5))
        app.buttons["activityChoices.done"].tap()
        XCTAssertTrue(app.buttons["journal.activity.Art class"].waitForExistence(timeout: 5))
        attach(app, "Daily activity — saved custom activity")
        app.terminate()
        app.launchArguments = ["-uiTesting", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.buttons["journal.activity.Art class"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["journal.activity.Breakfast"].exists)
        app.buttons["journal.addActivity"].tap()
        let custom = app.buttons["activityChoice.Art class"]
        for _ in 0..<4 where !custom.isHittable { app.swipeUp() }
        XCTAssertTrue(custom.isHittable)
    }

    @MainActor
    func testJournalVoiceReviewAndSeparateSymptoms() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipSetup", "-sampleJournalVoice"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.buttons["journal.speak"].waitForExistence(timeout: 5))
        attach(app, "Journal — activity list")
        app.buttons["journal.speak"].tap()
        XCTAssertTrue(app.buttons["journal.voice.stop"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["symptom.tiresQuickly"].exists)
        attach(app, "Journal — own microphone")
        app.buttons["journal.voice.stop"].tap()
        let save = app.buttons["journal.voice.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(app.staticTexts["journal.voice.reviewTranscript"].exists, "Show the transcript without an extra tap")
        XCTAssertTrue(app.buttons["journal.voice.activity.Medicine"].exists)
        XCTAssertTrue(app.buttons["journal.voice.activity.Breakfast"].exists)
        attach(app, "Journal — review activities")
        app.buttons["journal.voice.activity.Play"].tap()
        XCTAssertTrue(app.textFields["journal.draft.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Start time confirmed"].exists)
        XCTAssertTrue(app.staticTexts["Notes (optional)"].exists)
        attach(app, "Journal — edit voice activity")
        app.buttons["activity.removeEnd"].tap()
        XCTAssertTrue(app.buttons["activity.addEnd"].exists)
        XCTAssertTrue(app.buttons["journal.draft.save"].isEnabled)
        app.buttons["journal.draft.save"].tap()
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        app.buttons["journal.voice.addActivity"].tap()
        XCTAssertTrue(app.navigationBars["Add activity"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["journal.draft.save"].isEnabled)
        app.textFields["journal.draft.title"].tap()
        app.textFields["journal.draft.title"].typeText("Drawing")
        XCTAssertTrue(app.buttons["journal.draft.save"].isEnabled)
        app.buttons["journal.draft.save"].tap()
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(app.buttons["journal.voice.activity.Drawing"].exists)
        save.tap()
        XCTAssertTrue(app.buttons["journal.close"].waitForExistence(timeout: 5))
        attach(app, "Journal — saved activities")
        let activity = app.buttons["journal.activity.Breakfast"]
        for _ in 0..<4 where !activity.isHittable { app.swipeUp() }
        XCTAssertTrue(activity.isHittable)
        // Tapping a logged activity opens its detail; Edit opens the time wheel, note, Save and Delete.
        activity.tap()
        XCTAssertTrue(app.buttons["diary.detail.edit"].waitForExistence(timeout: 5))
        app.buttons["diary.detail.edit"].tap()
        XCTAssertTrue(app.buttons["activity.save"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["activity.delete"].exists)
        attach(app, "Journal — edit activity")
        app.buttons["activity.save"].tap()
        XCTAssertTrue(app.buttons["diary.detail.close"].waitForExistence(timeout: 5))
        app.buttons["diary.detail.close"].tap()
        XCTAssertTrue(app.buttons["journal.close"].waitForExistence(timeout: 5))
        app.buttons["journal.close"].tap()
        app.buttons["home.noteSign"].tap()
        XCTAssertTrue(app.navigationBars["Log symptoms"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["journal.speak"].exists)
        XCTAssertFalse(app.buttons["noteSign.speak"].exists)
        attach(app, "Symptoms — separate form")
        app.buttons["noteSign.cancel"].tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.buttons["history.calendar"].waitForExistence(timeout: 5))
        attach(app, "History — compact list")
        app.buttons["history.calendar"].tap()
        XCTAssertTrue(app.navigationBars["Calendar"].waitForExistence(timeout: 5))
        attach(app, "History — month status")
    }

    @MainActor
    func testCancellingVoiceReviewDoesNotSave() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipSetup", "-sampleJournalVoice"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        app.buttons["journal.speak"].tap()
        XCTAssertTrue(app.buttons["journal.voice.stop"].waitForExistence(timeout: 10))
        app.buttons["journal.voice.stop"].tap()
        XCTAssertTrue(app.buttons["journal.voice.save"].waitForExistence(timeout: 10))
        app.buttons["journal.voice.cancel"].tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 5))
        attach(app, "Journal — discard anchored to close")
        // Dismissing the confirmation keeps the draft intact.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["journal.voice.save"].exists)
        XCTAssertTrue(app.staticTexts["journal.voice.reviewTranscript"].exists)
        app.buttons["journal.voice.cancel"].tap()
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["journal.close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["journal.activity.Breakfast"].exists)
    }

    @MainActor
    func testRecurringDraftRequiresConfirmationAndSurvivesRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-persistentUITesting", "-resetTestData", "-sampleActivityTemplate"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        let draft = app.buttons["journal.template.Drawing"]
        for _ in 0..<5 where !draft.isHittable { app.swipeUp() }
        XCTAssertTrue(draft.isHittable)
        XCTAssertFalse(app.buttons["journal.activity.Drawing"].exists)
        attach(app, "Journal — recurring draft")
        draft.tap()
        // Confirming a planned activity is just its time and optional notes.
        XCTAssertTrue(app.buttons["activity.save"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["activity.repeat"].exists)
        attach(app, "Journal — confirm planned activity")
        app.buttons["activity.save"].tap()
        XCTAssertTrue(app.buttons["journal.activity.Drawing"].waitForExistence(timeout: 5))
        XCTAssertFalse(draft.exists)
        app.terminate()
        app.launchArguments = ["-uiTesting", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.buttons["journal.activity.Drawing"].waitForExistence(timeout: 5))
        XCTAssertFalse(draft.exists)
    }

    @MainActor
    /// No field is required, and a day's journal holds one of each activity: logging Breakfast again
    /// opens the one already there.
    func testJournalNeverRequiresFieldsAndKeepsOneOfEachActivity() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-persistentUITesting", "-resetTestData", "-sampleActivityTemplate"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        app.buttons["journal.addActivity"].tap()
        for _ in 0..<2 {
            app.buttons["activityChoice.Breakfast"].tap()
            let save = app.buttons["activity.save"]
            XCTAssertTrue(save.waitForExistence(timeout: 5))
            XCTAssertTrue(save.isEnabled)
            save.tap()
            XCTAssertTrue(app.buttons["activityChoices.done"].waitForExistence(timeout: 5))
        }
        app.buttons["journal.customActivity"].tap()
        let add = app.buttons["activity.addCustom"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertTrue(add.isEnabled)
        attach(app, "Journal — custom activity without required name")
        add.tap()
        XCTAssertTrue(app.buttons["activity.save"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["activity.save"].isEnabled)
        attach(app, "Journal — save with only a time")
        app.buttons["activity.save"].tap()
        app.buttons["activityChoices.done"].tap()
        XCTAssertTrue(app.buttons["journal.activity.Activity"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "journal.activity.Breakfast").count, 1)
        attach(app, "Journal — repeated and unnamed entries")
        app.terminate()
        app.launchArguments = ["-uiTesting", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.buttons["journal.activity.Activity"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "journal.activity.Breakfast").count, 1)
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
