import XCTest

final class PostRecordingUITests: XCTestCase {
    @MainActor
    func testFullRecordingDesignVariants() {
        continueAfterFailure = false
        for status in ["noChange", "abnormal"] {
            let app = launch(status: status)
            app.buttons["result.fullRecording"].tap()
            XCTAssertTrue(app.navigationBars["Full recording"].waitForExistence(timeout: 5))
            if status == "abnormal" {
                XCTAssertTrue(app.staticTexts.matching(identifier: "Different here").firstMatch.waitForExistence(timeout: 10))
            }
            attach(app, "Full recording — " + status)
            app.terminate()
        }
    }

    @MainActor
    func testPostECGSymptomsShareFormSaveOutcomesAndEmergency() {
        continueAfterFailure = false
        let app = launch()
        let add = app.buttons["result.addSymptoms"]
        add.tap()
        XCTAssertTrue(app.buttons["noteSign.save"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars.buttons["toolbar.emergency"].exists)
        XCTAssertFalse(app.navigationBars.buttons["Emergency help"].exists)
        XCTAssertFalse(app.buttons["noteSign.save"].isEnabled)
        app.buttons["symptom.fainted"].tap()
        app.buttons["noteSign.cancel"].tap()
        XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.staticTexts["Log Symptoms"].exists)
        XCTAssertFalse(app.buttons["result.emergency"].exists)
        for (symptom, title) in [("tiresQuickly", "Symptoms logged"), ("racingHeart", "Check with your doctor"), ("fainted", "Go to the hospital now")] {
            add.tap()
            XCTAssertTrue(app.buttons["symptom.\(symptom)"].waitForExistence(timeout: 5))
            if symptom == "racingHeart" { app.buttons["symptom.tiresQuickly"].tap() }
            if symptom == "fainted" { app.buttons["symptom.racingHeart"].tap() }
            app.buttons["symptom.\(symptom)"].tap()
            attach(app, "After ECG — shared symptoms — \(symptom)")
            app.saveSymptoms()
            XCTAssertTrue(app.staticTexts["symptoms.outcome.title"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["symptoms.outcome.title"].label, title)
            XCTAssertFalse(app.buttons["noteSign.recordNow"].exists)
            XCTAssertFalse(app.buttons["symptoms.logAnother"].exists)
            attach(app, "After ECG — outcome — \(symptom)")
            if symptom == "fainted" {
                XCTAssertTrue(app.buttons["emergency.callAmbulance"].exists)
                app.buttons["noteSign.notNow"].tap()
                XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 5))
            } else {
                app.buttons["symptoms.savedDone"].tap()
                XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 5))
                XCTAssertTrue(app.staticTexts["Review Symptoms"].exists)
            }
        }
        // iOS 27.2 exposes the prominent native tab by its label, without the Tab identifier.
        app.buttons["Get Help"].tap()
        XCTAssertTrue(app.staticTexts["emergency.title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["emergency.callAmbulance"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "[First-aid")).firstMatch.exists)
        attach(app, "Emergency — shared help destination")
        app.buttons["emergency.done"].tap()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSavedRecordingEditorUsesSameFormAndCancelDoesNotSave() {
        continueAfterFailure = false
        let app = launch()
        app.buttons["result.fullRecording"].tap()
        XCTAssertTrue(app.buttons["recording.close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["recording.details"].exists)
        attach(app, "After ECG — full recording")
        app.buttons["recording.close"].tap()
        app.buttons["result.done"].tap()
        app.tabButton("tab.history").tap()
        app.buttons["history.row"].firstMatch.tap()
        let edit = app.buttons["detail.editSymptoms"]
        for _ in 0..<6 where !edit.isHittable { app.swipeUp() }
        edit.tap()
        XCTAssertTrue(app.buttons["noteSign.save"].waitForExistence(timeout: 5))
        app.buttons["symptom.fainted"].tap()
        app.buttons["noteSign.cancel"].tap()
        XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.staticTexts["No symptoms noted"].exists)
        edit.tap()
        app.buttons["symptom.tiresQuickly"].tap()
        if app.buttons["noteSign.addNotes"].exists {
            let addNotes = app.buttons["noteSign.addNotes"]
            for _ in 0..<4 where !addNotes.isHittable || addNotes.frame.maxY > app.frame.height - 230 { app.swipeUp() }
            addNotes.tap()
        }
        let note = app.textFields["noteSign.note"]
        for _ in 0..<4 where !note.isHittable || note.frame.maxY > app.frame.height - 220 { app.swipeUp() }
        note.tap()
        note.typeText("Saved with this ECG")
        app.saveSymptoms()
        XCTAssertTrue(app.buttons["symptoms.savedDone"].waitForExistence(timeout: 5))
        attach(app, "History ECG — shared saved symptoms")
        app.buttons["symptoms.savedDone"].tap()
        XCTAssertTrue(app.staticTexts["detail.note"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["detail.note"].label, "Saved with this ECG")
        attach(app, "History ECG — saved symptom summary")
    }

    @MainActor
    func testHistoryRecordingSwipeAndMenuConfirmTheSelectedCheck() {
        continueAfterFailure = false
        let app = launch()
        app.buttons["result.done"].tap()
        app.tabButton("tab.history").tap()
        let rows = app.buttons.matching(identifier: "history.row")
        let row = rows.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let originalCount = rows.count
        row.swipeLeft()
        app.buttons["Delete"].tap()
        let alert = app.alerts["Delete this recording?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertEqual(rows.count, originalCount)
        row.press(forDuration: 1)
        app.buttons["Delete Recording"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Delete Recording"].tap()
        XCTAssertTrue(alert.wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertEqual(rows.count, originalCount - 1)
    }

    @MainActor
    func testOutcomeVariantsAndRetryPreservesSavedRecording() {
        continueAfterFailure = false
        for (status, title) in [("noChange", "All looks good"), ("abnormal", "Changes detected"), ("unsure", "Unable to determine")] {
            let app = launch(status: status)
            XCTAssertEqual(app.staticTexts["recording.savedTitle"].label, title)
            attach(app, "After ECG — \(status)")
            if status == "unsure" {
                app.buttons["result.retry"].tap()
                XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 5))
                app.buttons["flow.cancel"].tap()
                XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 5))
                app.tabButton("tab.history").tap()
                XCTAssertTrue(app.historyStatus("Unable to determine").waitForExistence(timeout: 5))
            } else {
                if status == "abnormal" {
                    XCTAssertFalse(app.buttons["result.emergency"].exists)
                    // Guidance is information only; calling lives on Get Help.
                    XCTAssertFalse(app.buttons["result.callClinic"].exists)
                    XCTAssertTrue(app.staticTexts["Watch for warning signs"].exists)
                    XCTAssertTrue(app.staticTexts["Contact Rakha's doctor within 24 hours"].exists)
                }
                app.buttons["result.done"].tap()
                XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 5))
            }
            app.terminate()
        }
    }

    @MainActor private func launch(status: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipSetup", "-uiTesting", "-forceDue", "-previewResult", status == "abnormal" ? "changeInPart" : "normal"]
        if let status { app.launchArguments += ["-previewStatus", status] }
        app.launch()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 15))
        return app
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 0.6) // Allow native sheet transitions to settle for visual evidence.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
