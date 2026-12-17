import XCTest

final class DesignStatesUITests: XCTestCase {
    @MainActor
    func testRecordingFigmaStates() {
        continueAfterFailure = false
        for state in ["preparationReady", "preparationElectrodes", "preparationDisconnected",
                      "recordingStart", "recordingMiddle", "recordingEnd", "recordingAlmostDone",
                      "moving", "disconnected", "signalLost", "saving"] {
            let app = XCUIApplication()
            app.launchArguments = ["-skipSetup", "-forceDue", "-uiTesting", "-testSimulatedVest",
                                   "-testDemoResult", "usual", "-sessionPreview", state]
            app.launch()
            XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
            app.buttons["home.start"].tap()
            if state.hasPrefix("preparation") {
                XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 5))
                XCTAssertEqual(app.buttons["signal.start"].isEnabled, state == "preparationReady")
                XCTAssertFalse(app.buttons["signal.checkAgain"].exists)
            } else if state == "disconnected" || state == "signalLost" {
                XCTAssertTrue(app.staticTexts[state == "disconnected" ? "Vest Disconnected" : "Signal Lost"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["session.giveUp"].isHittable)
            } else if state == "saving" {
                XCTAssertTrue(app.staticTexts["recording.complete.title"].waitForExistence(timeout: 5))
            } else {
                XCTAssertTrue(app.staticTexts["session.timer"].waitForExistence(timeout: 5))
                let times = ["recordingStart": "10:00", "recordingMiddle": "07:30", "recordingEnd": "00:30", "recordingAlmostDone": "00:01", "moving": "02:30"]
                XCTAssertEqual(app.staticTexts["session.timer"].label, times[state])
                if state == "moving" { XCTAssertTrue(app.staticTexts["ATTENTION"].exists) }
            }
            XCTAssertFalse(app.staticTexts["Demo comparison"].exists)
            attach(app, "Figma session — \(state)")
            app.terminate()
        }
    }

    @MainActor
    func testFittingRecordingScreensDoNotScroll() {
        for state in ["preparationReady", "recordingStart", "saving"] {
            let app = XCUIApplication()
            app.launchArguments = ["-skipSetup", "-forceDue", "-uiTesting", "-testSimulatedVest",
                                   "-sessionPreview", state]
            app.launch()
            app.buttons["home.start"].tap()
            let label = state == "preparationReady" ? app.staticTexts["Electrodes"] : app.staticTexts[state == "saving" ? "recording.complete.title" : "session.timer"]
            XCTAssertTrue(label.waitForExistence(timeout: 5))
            let before = label.frame.minY
            app.swipeUp()
            XCTAssertEqual(label.frame.minY, before, accuracy: 2, state)
            app.terminate()
        }
    }

    @MainActor
    func testExternalVestIsTheDefaultRecordingFlow() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipSetup", "-forceDue"]
        app.launch()
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.staticTexts["The vest is not connected"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Choose a device"].exists)
        XCTAssertFalse(app.buttons["source.onPhone"].exists)
        XCTAssertFalse(app.buttons["signal.start"].isEnabled)
        attach(app, "External vest — disconnected preparation")
        app.buttons["session.connectionSettings"].tap()
        XCTAssertTrue(app.staticTexts["bluetooth.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["source.onPhone"].exists)
        attach(app, "External vest — connect directly")
        app.buttons["session.settingsBack"].tap()
        XCTAssertTrue(app.staticTexts["The vest is not connected"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testVestOnboardingDesignStates() {
        continueAfterFailure = false
        for state in ["initial", "denied", "searching", "found", "connected"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-testBluetoothState", state]
            app.launch()
            if state == "found" {
                XCTAssertTrue(app.buttons["bluetooth.confirmConnect"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["VEST-0783"].exists)
                XCTAssertFalse(app.staticTexts["Nearby vests"].exists)
                attach(app, "Vest Found — automatic sheet")
                app.buttons["Not My Vest"].tap()
                XCTAssertTrue(app.buttons["bluetooth.confirmConnect"].waitForNonExistence(timeout: 3))
            } else if state == "searching" {
                XCTAssertTrue(app.staticTexts["1. Switch the vest on"].waitForExistence(timeout: 5))
                attach(app, "Vest — searching")
            } else if state == "initial" {
                XCTAssertTrue(app.buttons["bluetooth.scan"].waitForExistence(timeout: 5))
                let before = app.staticTexts["bluetooth.title"].frame
                app.swipeUp()
                XCTAssertEqual(app.staticTexts["bluetooth.title"].frame.minY, before.minY, accuracy: 2)
                XCTAssertTrue(app.buttons["bluetooth.scan"].isHittable)
                attach(app, "Connect your vest — static")
            } else {
                XCTAssertTrue(app.staticTexts["bluetooth.title"].waitForExistence(timeout: 5))
                attach(app, "Vest — \(state)")
                app.buttons[state == "connected" ? "bluetooth.next" : "bluetooth.later"].tap()
                XCTAssertTrue(app.buttons["setup.skipNotifications"].waitForExistence(timeout: 5))
            }
            app.terminate()
        }
    }

    @MainActor
    func testDemoResultChoicesAndRecordingComplete() {
        continueAfterFailure = false
        for (choice, title) in [("changed", "Changes detected"), ("unclear", "Unable to determine")] {
            let app = launch("normal", result: choice)
            app.buttons["home.start"].tap()
            XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
            XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isHittable, toEqual: true, timeout: 10))
            app.buttons["signal.start"].tap()
            XCTAssertTrue(app.staticTexts["recording.complete.title"].waitForExistence(timeout: 12))
            XCTAssertTrue(app.staticTexts["recording.complete.title"].label.contains("Comparing with Rakha"))
            attach(app, "Recording complete — demo comparison")
            XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 15))
            XCTAssertEqual(app.staticTexts["recording.savedTitle"].label, title)
            // The parent never sees that a result is scripted.
            XCTAssertFalse(app.staticTexts["Demo · no ML analysis"].exists)
            attach(app, "Demo result — \(choice)")
            app.terminate()
        }
    }

    @MainActor
    func testDemoLiveControlsTriggerMovementAndDisconnect() {
        continueAfterFailure = false
        let app = launch("normal", realTime: true)
        prepareAndStart(app)
        XCTAssertTrue(app.buttons["demo.live"].waitForExistence(timeout: 5))
        app.buttons["demo.live"].tap()
        XCTAssertTrue(app.buttons["Child moving"].wait(for: \.isHittable, toEqual: true, timeout: 3))
        app.buttons["Child moving"].tap()
        XCTAssertTrue(app.staticTexts["ATTENTION"].waitForExistence(timeout: 5))
        attach(app, "Demo live — movement")
        app.buttons["demo.live"].tap()
        XCTAssertTrue(app.buttons["Vest disconnects"].wait(for: \.isHittable, toEqual: true, timeout: 3))
        app.buttons["Vest disconnects"].tap()
        XCTAssertTrue(app.staticTexts["Vest Disconnected"].waitForExistence(timeout: 5))
        attach(app, "Demo live — disconnected")
    }

    @MainActor
    func testPreparationBlocksMissingConnectionAndElectrodes() {
        continueAfterFailure = false
        for scenario in ["noSignal", "looseElectrode"] {
            let app = launch(scenario)
            app.buttons["home.start"].tap()
            XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", scenario == "noSignal" ? "not connected" : "sending data")).firstMatch.waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["signal.start"].isEnabled)
            if scenario == "noSignal" {
                XCTAssertTrue(app.staticTexts["The vest is not connected"].exists)
            } else {
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "sending data")).firstMatch.exists)
            }
            attach(app, "Preparation — \(scenario)")
            app.buttons["flow.cancel"].tap()
            XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func testDisconnectedRecordingShowsRecoveryAndRestarts() {
        continueAfterFailure = false
        let app = launch("vestDisconnectedDuringRecording")
        prepareAndStart(app)
        XCTAssertTrue(app.staticTexts["Vest Disconnected"].waitForExistence(timeout: 8))
        attach(app, "Recording — disconnected")
        XCTAssertTrue(app.buttons["session.giveUp"].isHittable)
        app.buttons["session.giveUp"].tap()
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 40))
        attach(app, "Recording — saved")
        let addSymptoms = app.buttons["result.addSymptoms"]
        XCTAssertTrue(addSymptoms.waitForExistence(timeout: 5))
        for _ in 0..<4 where !addSymptoms.isHittable || addSymptoms.frame.maxY > app.buttons["result.done"].frame.minY - 12 {
            app.swipeUp()
        }
        XCTAssertTrue(addSymptoms.isHittable)
        addSymptoms.tap()
        XCTAssertTrue(app.buttons["symptom.tiresQuickly"].waitForExistence(timeout: 5))
        app.buttons["symptom.tiresQuickly"].tap()
        if app.buttons["noteSign.addNotes"].exists {
            let addNotes = app.buttons["noteSign.addNotes"]
            for _ in 0..<4 where !addNotes.isHittable || addNotes.frame.maxY > app.frame.height - 230 { app.swipeUp() }
            addNotes.tap()
        }
        let note = app.textFields["noteSign.note"]
        for _ in 0..<4 where !note.isHittable || note.frame.maxY > app.frame.height - 220 { app.swipeUp() }
        note.tap()
        note.typeText("Rested after the recording")
        app.saveSymptoms()
        XCTAssertTrue(app.buttons["symptoms.savedDone"].waitForExistence(timeout: 5))
        app.buttons["symptoms.savedDone"].tap()
        XCTAssertTrue(app.navigationBars["Log symptoms"].wait(for: \.exists, toEqual: false, timeout: 5))
        Thread.sleep(forTimeInterval: 0.6) // UIKit finishes dismissing the notes sheet before accepting navigation.
        let recordingDetails = app.buttons["result.fullRecording"]
        for _ in 0..<4 where !recordingDetails.isHittable || recordingDetails.frame.maxY > app.frame.height - 140 { app.swipeUp() }
        recordingDetails.tap()
        XCTAssertTrue(app.buttons["recording.close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["recording.details"].exists)
        XCTAssertTrue(app.otherElements["Recorded ECG, from 0 seconds"].exists)
        app.buttons["recording.close"].tap()
        app.buttons["result.done"].tap()
        app.tabButton("tab.history").tap()
        app.buttons["history.row"].firstMatch.tap()
        XCTAssertTrue(app.buttons["recording.fullSignal"].waitForExistence(timeout: 5))
        let savedNote = app.staticTexts["detail.note"]
        for _ in 0..<5 where !savedNote.exists { app.swipeUp() }
        XCTAssertEqual(savedNote.label, "Rested after the recording")
        let fullSignal = app.buttons["recording.fullSignal"]
        for _ in 0..<4 where !fullSignal.isHittable { app.swipeDown() }
        fullSignal.tap()
        XCTAssertTrue(app.navigationBars["Full recording"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["0:00"].exists)
        attach(app, "ECG — full saved signal")
        XCTAssertTrue(app.otherElements["Recorded ECG, from 0 seconds"].exists)
        app.navigationBars["Full recording"].buttons.firstMatch.tap()
        let delete = app.buttons["detail.delete"]
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let alert = app.alerts["Delete this recording?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        attach(app, "History — confirm ECG deletion")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(delete.isHittable)
        delete.tap()
        alert.buttons["Delete Recording"].tap()
        XCTAssertTrue(app.buttons["history.calendar"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMovementWarningAndRecordingTimer() {
        continueAfterFailure = false
        let app = launch("movementDuringRecording", realTime: true)
        prepareAndStart(app)
        XCTAssertTrue(app.staticTexts["session.timer"].waitForExistence(timeout: 5))
        attach(app, "Recording — timer")
        XCTAssertTrue(app.staticTexts["ATTENTION"].waitForExistence(timeout: 20))
        attach(app, "Recording — movement")
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 40))
        XCTAssertTrue(app.staticTexts["All looks good"].exists)
        attach(app, "Result — continuous background behind Done")
    }

    @MainActor
    func testSymptomNoteConfirmationAndLogAnother() {
        continueAfterFailure = false
        let app = launch("normal")
        let symptoms = app.buttons["home.noteSign"]
        for _ in 0..<4 where !symptoms.isHittable { app.swipeUp() }
        symptoms.tap()
        XCTAssertTrue(app.buttons["noteSign.addNotes"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["noteSign.note"].exists)
        XCTAssertFalse(app.buttons["noteSign.save"].isEnabled)
        attach(app, "Symptoms — entry")
        if app.buttons["noteSign.addNotes"].exists {
            let addNotes = app.buttons["noteSign.addNotes"]
            for _ in 0..<4 where !addNotes.isHittable || addNotes.frame.maxY > app.frame.height - 230 { app.swipeUp() }
            addNotes.tap()
        }
        let note = app.textFields["noteSign.note"]
        for _ in 0..<4 where !note.isHittable || note.frame.maxY > app.frame.height - 220 { app.swipeUp() }
        note.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        note.typeText("Rested after school")
        app.saveSymptoms()
        XCTAssertTrue(app.buttons["symptoms.savedDone"].waitForExistence(timeout: 5))
        attach(app, "Symptoms — saved")
        app.buttons["symptoms.logAnother"].tap()
        XCTAssertTrue(app.buttons["noteSign.save"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["noteSign.save"].isEnabled)
        app.buttons["noteSign.cancel"].tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Rested after school")).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testThreeSymptomOutcomesAndWeekNavigation() {
        continueAfterFailure = false
        let app = launch("normal")
        for (symptom, title) in [("tiresQuickly", "Symptoms logged"), ("racingHeart", "Check with your doctor"), ("fainted", "Go to the hospital now")] {
            let open = app.buttons["home.noteSign"]
            for _ in 0..<4 where !open.isHittable { app.swipeUp() }
            open.tap()
            XCTAssertTrue(app.buttons["symptom.\(symptom)"].waitForExistence(timeout: 5))
            app.buttons["symptom.\(symptom)"].tap()
            app.saveSymptoms()
            XCTAssertTrue(app.staticTexts["symptoms.outcome.title"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["symptoms.outcome.title"].label, title)
            attach(app, "Symptoms — \(symptom)")
            if symptom == "tiresQuickly" {
                XCTAssertFalse(app.buttons["noteSign.recordNow"].exists)
                app.buttons["symptoms.savedDone"].tap()
            } else {
                XCTAssertEqual(app.buttons["noteSign.recordNow"].exists, symptom == "racingHeart")
                XCTAssertEqual(app.buttons["emergency.callAmbulance"].exists, symptom == "fainted")
                app.buttons["noteSign.notNow"].tap()
            }
            XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 5))
        }
        app.tabButton("tab.history").tap()
        app.buttons["history.previousWeek"].tap()
        XCTAssertTrue(app.buttons["history.today"].waitForExistence(timeout: 5))
        app.buttons["history.nextWeek"].tap()
        XCTAssertTrue(app.buttons["history.today"].wait(for: \.exists, toEqual: false, timeout: 5))
        attach(app, "History — week navigation")
    }

    @MainActor private func launch(_ scenario: String, realTime: Bool = false, result: String = "usual") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipSetup", "-forceDue", "-scenario", scenario, "-uiTesting", "-testSimulatedVest", "-testDemoResult", result] + (realTime ? ["-testRealTime"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor private func prepareAndStart(_ app: XCUIApplication) {
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        attach(app, "Preparation — ready")
        app.buttons["signal.start"].tap()
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        // Capture the settled screen, not a frame halfway through a navigation crossfade.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
