import XCTest

/// End-to-end coverage of the local app. A separate database is used for relaunch tests.
final class ECGUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testOnboardingCopyAndPersonalisedJournal() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting", "-resetTestData"]
        app.launch()
        completeSetup(app)
        XCTAssertTrue(app.staticTexts["Start ECG Check"].exists)
        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.navigationBars["Rakha's Activity Journal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["journal.speak"].exists)
        XCTAssertFalse(app.buttons["activityChoice.Breakfast"].exists, "Unconfirmed activities belong in the chooser")
        attach(app, "Daily activity — empty journal")
        app.buttons["journal.addActivity"].tap()
        XCTAssertTrue(app.buttons["activityChoice.Breakfast"].waitForExistence(timeout: 5))
        attach(app, "Daily activity — choices")
        app.buttons["activityChoice.Breakfast"].tap()
        XCTAssertTrue(app.buttons["activity.save"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["activity.moreDetails"].exists, "The activity sheet is just the time and optional notes")
        XCTAssertFalse(app.buttons["activity.addEnd"].exists)
        attach(app, "Daily activity — review")
        app.buttons["activity.save"].tap()
        app.buttons["activityChoices.done"].tap()
        XCTAssertTrue(app.buttons["journal.activity.Breakfast"].waitForExistence(timeout: 5))
        attach(app, "Daily activity — saved")
        app.buttons["journal.close"].tap()
        app.buttons["home.noteSign"].tap()
        XCTAssertTrue(app.staticTexts["How is Rakha feeling?"].waitForExistence(timeout: 5))
        let worried = app.buttons["symptom.worried"]
        for _ in 0..<3 where !worried.isHittable { app.swipeUp() }
        // The final design's eighth tile; it opens the note field.
        XCTAssertEqual(worried.label, "Something else")
        worried.tap()
        XCTAssertTrue(worried.isSelected)
        attach(app, "Symptoms — worried selected")
        app.terminate()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.navigationBars["Rakha's Activity Journal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["journal.activity.Breakfast"].exists)
    }

    @MainActor
    func testDarkOnboardingAndCodeEntry() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting", "-resetTestData", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        completeSetup(app)
        attach(app, "Dark — Home")
        app.buttons["home.noteSign"].tap()
        XCTAssertTrue(app.buttons["symptom.worried"].waitForExistence(timeout: 5))
        attach(app, "Dark — symptoms")
    }

    @MainActor
    func testDeniedNotificationsDoNotBlockSetupOrRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting", "-resetTestData"]
        app.launch()
        completeSetup(app, denyNotifications: true)
        assertNotificationsDisabled(app)
        app.terminate()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        assertNotificationsDisabled(app)
    }

    @MainActor
    private func assertNotificationsDisabled(_ app: XCUIApplication) {
        // Profile has no Notifications screen; a denied permission still leaves the reminder times editable.
        app.buttons["home.profile"].tap()
        XCTAssertTrue(app.datePickers["reminders.journalTime"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["profile.reminders"].exists)
    }

    @MainActor
    func testLocalSetupJournalRecordingAndRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting", "-resetTestData"]
        app.launch()
        completeSetup(app)
        attach(app, "Today — local profile")

        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.buttons["journal.addActivity"].waitForExistence(timeout: 5))
        app.buttons["journal.addActivity"].tap()
        XCTAssertTrue(app.buttons["journal.customActivity"].waitForExistence(timeout: 5))
        for _ in 0..<4 where !app.buttons["journal.customActivity"].isHittable { app.swipeUp() }
        app.buttons["journal.customActivity"].tap()
        XCTAssertTrue(app.textFields["activity.title"].waitForExistence(timeout: 5))
        app.textFields["activity.title"].tap()
        app.textFields["activity.title"].typeText("Sport")
        app.buttons["activity.addCustom"].tap()
        let activityNote = app.activityNoteField()
        XCTAssertTrue(activityNote.waitForExistence(timeout: 5))
        activityNote.tap()
        activityNote.typeText("Football after school")
        app.buttons["activity.save"].tap()
        app.buttons["activityChoices.done"].tap()
        XCTAssertTrue(app.buttons["journal.activity.Sport"].waitForExistence(timeout: 5))
        attach(app, "Journal — saved activity")
        app.buttons["journal.close"].tap()

        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 5))
        attach(app, "Recording — source selection")
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 10))
        attach(app, "Recording — preparation")
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["recording.savedTitle"].exists)
        XCTAssertFalse(app.staticTexts["No change"].exists)
        attach(app, "Recording — saved without analysis")
        app.buttons["result.done"].tap()

        app.buttons["home.profile"].tap()
        XCTAssertTrue(app.buttons["profile.sync"].waitForExistence(timeout: 5))
        // Team tools sit at the bottom of the Profile list, shown only in test runs.
        for _ in 0..<5 where !app.buttons["profile.edit"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["profile.link"].exists)
        app.buttons["profile.edit"].tap()
        let name = app.textFields["profile.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Rakha Wijaya")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Rakha Hanif")
        app.buttons["profile.save"].tap()
        XCTAssertTrue(app.navigationBars["Rakha Hanif"].waitForExistence(timeout: 5))
        attach(app, "Profile — edited")
        app.terminate()

        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["setup.title"].exists)
        app.buttons["home.profile"].tap()
        XCTAssertTrue(app.staticTexts["Rakha Hanif"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.scrollViews["history.weekStrip"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Football after school"].waitForExistence(timeout: 5))
        attach(app, "History — journal after relaunch")
        XCTAssertTrue(app.historyStatus("Recording saved").waitForExistence(timeout: 5))
        attach(app, "History — ECG after relaunch")

        app.tabButton("tab.today").tap()
        app.buttons["home.profile"].tap()
        for _ in 0..<5 where !app.buttons["profile.data"].isHittable { app.swipeUp() }
        app.buttons["profile.data"].tap()
        XCTAssertTrue(app.buttons["data.export"].waitForExistence(timeout: 5))
        app.buttons["data.export"].tap()
        XCTAssertTrue(app.buttons["data.share"].waitForExistence(timeout: 10))
        attach(app, "Data — archive ready")
    }

    /// The facilitator panel, from a long press on the Profile footer: open a result straight away,
    /// then add symptoms and a check to today's History.
    @MainActor
    func testDemoControlsShowResultAndAddToHistory() {
        let app = launchDemo(["-resetTestData"])
        app.buttons["home.profile"].tap()
        let footer = app.staticTexts["profile.facilitator"]
        for _ in 0..<5 where !footer.isHittable { app.swipeUp() }
        footer.press(forDuration: 1.5)
        let show = app.buttons["facilitator.show.changed"]
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        for _ in 0..<5 where !show.isHittable { app.swipeUp() }
        attach(app, "Facilitator — demo actions")
        show.tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Changes detected"].exists)
        app.buttons["result.done"].tap()

        XCTAssertTrue(app.navigationBars["Facilitator"].waitForExistence(timeout: 5))
        let addSymptoms = app.buttons["facilitator.addSymptoms"]
        for _ in 0..<5 where !addSymptoms.isHittable { app.swipeUp() }
        attach(app, "Facilitator — add to History")
        addSymptoms.tap()
        XCTAssertTrue(app.staticTexts["Added symptoms to today in History."].waitForExistence(timeout: 5))
        app.buttons["facilitator.addCheck"].tap()
        let addUnclear = app.buttons["facilitator.addCheck.unclear"].firstMatch
        XCTAssertTrue(addUnclear.waitForExistence(timeout: 5))
        addUnclear.tap()
        XCTAssertTrue(app.staticTexts["Added a check to today in History."].waitForExistence(timeout: 15))

        app.buttons["Done"].tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.historyStatus("Unable to determine").waitForExistence(timeout: 5))
        XCTAssertTrue(app.historyStatus("A change was found").exists)
        XCTAssertTrue(app.staticTexts["Heart pounding, Tired quickly"].exists)
        attach(app, "History after the facilitator panel")
    }

    @MainActor
    func testCSVImportIsSavedWithoutAClinicalConclusion() {
        let app = launchDemo(["-pickSample", "sample-normal"])
        app.buttons["home.profile"].tap()
        let sourceSettings = app.buttons["Recording source"]
        for _ in 0..<5 where !sourceSettings.isHittable { app.swipeUp() }
        sourceSettings.tap()
        app.buttons["Import CSV file"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        // Wait for the previous screen's bar: tapping during the pop animation finds no bar at all.
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        app.buttons["home.start"].tap()
        app.buttons["flow.chooseFile"].tap()
        XCTAssertTrue(app.buttons["check.continue"].waitForExistence(timeout: 15))
        app.buttons["check.continue"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 15))
        // An imported file is saved without a conclusion.
        XCTAssertEqual(app.staticTexts["recording.savedTitle"].label, "Recording saved")
        XCTAssertFalse(app.buttons["result.callAmbulance"].exists)
        attach(app, "Imported ECG — capture only")
        app.buttons["result.done"].tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.historyStatus("Recording saved").waitForExistence(timeout: 5))
    }

    @MainActor
    func testSymptomCanStartALinkedRecording() {
        let app = launchDemo()
        app.buttons["home.noteSign"].tap()
        XCTAssertTrue(app.buttons["symptom.racingHeart"].waitForExistence(timeout: 5))
        app.buttons["symptom.racingHeart"].tap()
        app.saveSymptoms()
        XCTAssertTrue(app.buttons["noteSign.recordNow"].waitForExistence(timeout: 5))
        app.buttons["noteSign.recordNow"].tap()
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 20))
        app.buttons["result.done"].tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.buttons["history.diaryRow"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["history.diaryRow"].firstMatch.tap()
        for _ in 0..<3 where !app.buttons["diary.recordingLink"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["diary.recordingLink"].waitForExistence(timeout: 5))
        app.buttons["diary.recordingLink"].tap()
        XCTAssertTrue(app.staticTexts["recording.savedTitle"].waitForExistence(timeout: 5))
        attach(app, "Symptoms — linked ECG")
    }

    @MainActor
    func testStoppingPreparationReturnsHomeWithoutAResult() {
        let app = launchDemo()
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["flow.cancel"].waitForExistence(timeout: 5))
        app.buttons["flow.cancel"].tap()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["result.done"].exists)
    }

    @MainActor
    func testStartOverCanBeCancelledAndPersistsAnEmptyOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting", "-resetTestData"]
        app.launch()
        completeSetup(app)
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 20))
        app.buttons["result.done"].tap()
        app.buttons["home.profile"].tap()
        for _ in 0..<5 where !app.buttons["profile.startOver"].isHittable { app.swipeUp() }
        app.buttons["profile.startOver"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "profile.cancelStartOver").firstMatch.waitForExistence(timeout: 5))
        attach(app, "Profile — start over confirmation")
        app.buttons.matching(identifier: "profile.cancelStartOver").firstMatch.tap()
        XCTAssertTrue(app.buttons["profile.startOver"].isHittable)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.historyStatus("Recording saved").waitForExistence(timeout: 5))
        app.tabButton("tab.today").tap()
        app.buttons["home.profile"].tap()
        for _ in 0..<5 where !app.buttons["profile.startOver"].isHittable { app.swipeUp() }
        app.buttons["profile.startOver"].tap()
        app.buttons.matching(identifier: "profile.confirmStartOver").firstMatch.tap()
        XCTAssertTrue(app.buttons["data.deletedDone"].waitForExistence(timeout: 5))
        attach(app, "Profile — data deleted")
        app.buttons["data.deletedDone"].tap()
        XCTAssertTrue(app.staticTexts["Welcome to Baymo"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Welcome to Baymo"].waitForExistence(timeout: 10))
        completeSetup(app)
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.scrollViews["history.weekStrip"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.historyStatus("Recording saved").exists)
        XCTAssertFalse(app.buttons["history.row"].exists)
        XCTAssertTrue(app.staticTexts["Nothing logged"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDeleteAllStartsSetupAgain() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting", "-resetTestData"]
        app.launch()
        completeSetup(app)
        app.buttons["home.profile"].tap()
        for _ in 0..<5 where !app.buttons["profile.data"].isHittable { app.swipeUp() }
        app.buttons["profile.data"].tap()
        app.buttons["data.deleteAll"].tap()
        app.alerts.buttons["Delete all data"].tap()
        XCTAssertTrue(app.buttons["data.deletedDone"].waitForExistence(timeout: 5))
        app.buttons["data.deletedDone"].tap()
        XCTAssertTrue(app.staticTexts["setup.title"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.staticTexts["setup.title"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["setup.title"].label, "Welcome to Baymo")
    }

    @MainActor
    private func completeSetup(_ app: XCUIApplication, denyNotifications: Bool = false) {
        XCTAssertTrue(app.buttons["setup.continue"].waitForExistence(timeout: 10))
        attach(app, "Welcome")
        let contentTop = app.scrollViews.firstMatch.frame.minY
        app.buttons["setup.continue"].tap()
        XCTAssertTrue(app.staticTexts["This app doesn't replace medical advice"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.scrollViews.firstMatch.frame.minY, contentTop, accuracy: 2, "Back button must not shift the page")
        XCTAssertFalse(app.staticTexts["Your child's care comes first"].exists)
        XCTAssertTrue(app.staticTexts["It records your child's heart activity for their care team to review. It doesn't replace professional diagnosis."].exists)
        attach(app, "Onboarding — purpose")
        app.buttons["setup.back"].tap()
        XCTAssertTrue(app.staticTexts["Welcome to Baymo"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.scrollViews.firstMatch.frame.minY, contentTop, accuracy: 2)
        app.buttons["setup.continue"].tap()
        app.buttons["setup.continue"].tap()
        XCTAssertTrue(app.staticTexts["What we record"].waitForExistence(timeout: 5))
        attach(app, "Onboarding — what we record")
        app.buttons["setup.privacy"].tap()
        XCTAssertTrue(app.buttons["setup.privacyDone"].waitForExistence(timeout: 5))
        attach(app, "Onboarding — privacy policy")
        app.buttons["setup.privacyDone"].tap()
        app.buttons["setup.continue"].tap()
        let code = app.textFields["setup.doctorCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["This is provided by your doctor to connect your phone to your child's health records."].exists)
        XCTAssertFalse(app.buttons["setup.continue"].isEnabled)
        attach(app, "Onboarding — doctor code")
        code.tap()
        code.typeText("654321")
        app.buttons["setup.continue"].tap()
        let hint = app.staticTexts["setup.codeHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertTrue(hint.label.contains("doesn't match our records"))
        attach(app, "Onboarding — invalid code digits")
        code.tap()
        code.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "123456")
        attach(app, "Onboarding — filled code digits")
        app.buttons["setup.continue"].tap()
        XCTAssertTrue(app.staticTexts["Rakha Wijaya"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Profile connected"].waitForExistence(timeout: 5))
        attach(app, "Onboarding — profile ready")
        app.buttons["setup.continue"].tap()
        XCTAssertTrue(app.staticTexts["bluetooth.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["source.onPhone"].exists)
        attach(app, "Onboarding — connect the vest")
        // The first vest page has a single Continue; Not Now appears once the search starts.
        if !app.buttons["bluetooth.later"].exists { app.buttons["bluetooth.scan"].tap() }
        XCTAssertTrue(app.buttons["bluetooth.later"].waitForExistence(timeout: 5))
        app.buttons["bluetooth.later"].tap()
        XCTAssertTrue(app.buttons["setup.skipNotifications"].waitForExistence(timeout: 5))
        attach(app, "Onboarding — notifications")
        if denyNotifications {
            app.buttons["setup.continue"].tap()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let deny = springboard.alerts.buttons.matching(NSPredicate(format: "label MATCHES[c] %@", "don.t allow")).firstMatch
            // iOS only presents the alert before the first decision; later requests return denied.
            if deny.waitForExistence(timeout: 5) {
                let permission = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                permission.name = "Notifications — system permission denied"
                permission.lifetime = .keepAlways
                add(permission)
                deny.tap()
            }
            XCTAssertTrue(app.datePickers["setup.reminder.0"].waitForExistence(timeout: 5))
            attach(app, "Notifications — continued after denial")
            app.buttons["setup.back"].tap()
            XCTAssertTrue(app.buttons["setup.skipNotifications"].waitForExistence(timeout: 5))
            app.buttons["setup.continue"].tap()
            XCTAssertTrue(app.datePickers["setup.reminder.0"].waitForExistence(timeout: 5), "An already denied permission must not block setup")
        } else {
            app.buttons["setup.skipNotifications"].tap()
        }
        XCTAssertTrue(app.buttons["setup.continue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.datePickers["setup.reminder.0"].exists)
        XCTAssertTrue(app.datePickers["reminders.journalTime"].exists)
        XCTAssertTrue(app.staticTexts["Log the day"].exists)
        XCTAssertFalse(app.staticTexts["Reminder 1"].exists)
        attach(app, "Onboarding — reminders")
        app.buttons["setup.continue"].tap()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func launchDemo(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-skipSetup"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCUIApplication {
    /// Log symptoms: Next opens the start-time sheet, whose Save saves.
    func saveSymptoms() {
        buttons["noteSign.save"].tap()
        let confirm = buttons["noteSign.confirmTime"]
        if confirm.waitForExistence(timeout: 5) { confirm.tap() }
    }

    /// The activity sheet's optional note under the time wheel. Older builds hid it behind a row.
    func activityNoteField() -> XCUIElement {
        let field = textFields["activity.note"]
        if !field.waitForExistence(timeout: 2) {
            let open = buttons["activity.addNotes"]
            if open.waitForExistence(timeout: 5) { open.tap() }
        }
        return field
    }

    /// A History row's status, which reads "Recording saved · 30 secs".
    func historyStatus(_ title: String) -> XCUIElement {
        staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    /// A tab bar button by its identifier, falling back to its label: on iOS 27 a Tab's identifier
    /// sometimes isn't exposed right after a full-screen cover closes.
    func tabButton(_ identifier: String) -> XCUIElement {
        let byID = buttons[identifier]
        if byID.waitForExistence(timeout: 2) { return byID }
        let label = ["tab.today": "Today", "tab.history": "History", "toolbar.emergency": "Get Help"][identifier] ?? identifier
        return tabBars.buttons[label].exists ? tabBars.buttons[label] : buttons[label]
    }
}
