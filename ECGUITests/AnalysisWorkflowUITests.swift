import XCTest

final class AnalysisWorkflowUITests: XCTestCase {
    @MainActor
    func testBaselineVersionsAndReprocessingSurviveRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting", "-resetTestData", "-pickSample", "sample-normal"]
        app.launch()
        XCTAssertTrue(app.buttons["setup.continue"].waitForExistence(timeout: 10))
        app.buttons["setup.continue"].tap()
        app.buttons["setup.continue"].tap()
        app.buttons["setup.continue"].tap()
        let code = app.textFields["setup.doctorCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.tap(); code.typeText("123456")
        app.buttons["setup.continue"].tap() // Profile ready
        app.buttons["setup.continue"].tap() // Vest source
        XCTAssertTrue(app.buttons["bluetooth.scan"].waitForExistence(timeout: 5))
        app.buttons["bluetooth.scan"].tap() // Simulator reports Bluetooth unavailable.
        XCTAssertTrue(app.buttons["bluetooth.later"].waitForExistence(timeout: 5))
        app.buttons["bluetooth.later"].tap() // Notifications
        app.buttons["setup.skipNotifications"].tap()
        app.buttons["setup.continue"].tap() // Reminder times
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 20))
        app.buttons["result.done"].tap()
        app.buttons["home.profile"].tap()
        reveal(app.buttons["profile.analysis"], in: app)
        app.buttons["profile.analysis"].tap()
        XCTAssertTrue(app.buttons["analysis.recording"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["analysis.recording"].firstMatch.tap()
        XCTAssertEqual(app.staticTexts["analysis.state"].label, "Demo completed")
        app.buttons["analysis.retry"].tap()
        XCTAssertTrue(app.staticTexts["analysis.state"].wait(for: \.label, toEqual: "Model not connected", timeout: 5))
        attach(app, "Analysis — demo baseline ready, model not connected")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        reveal(app.buttons["profile.baseline"], in: app)
        app.buttons["profile.baseline"].tap()
        XCTAssertTrue(app.staticTexts["Active · version 1"].waitForExistence(timeout: 5))
        app.buttons["baseline.choose"].tap()
        app.buttons["baseline.pickRecording"].firstMatch.tap()
        XCTAssertTrue(app.buttons["baseline.save"].waitForExistence(timeout: 5))
        attach(app, "Baseline — saved ECG preview")
        app.buttons["baseline.save"].tap()
        XCTAssertTrue(app.buttons["baseline.version.2"].waitForExistence(timeout: 5))
        app.buttons["baseline.import"].tap()
        XCTAssertTrue(app.buttons["baseline.save"].waitForExistence(timeout: 10))
        app.buttons["baseline.save"].tap()
        XCTAssertTrue(app.buttons["baseline.version.3"].waitForExistence(timeout: 5))
        attach(app, "Baseline — immutable versions")
        app.buttons["baseline.version.2"].tap()
        app.buttons["baseline.activate"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        reveal(app.buttons["profile.analysis"], in: app)
        app.buttons["profile.analysis"].tap()
        app.buttons["analysis.recording"].firstMatch.tap()
        app.buttons["analysis.retry"].tap()
        let state = app.staticTexts["analysis.state"]
        let noModel = NSPredicate(format: "label == %@", "Model not connected")
        expectation(for: noModel, evaluatedWith: state)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.staticTexts["Baseline version 2"].exists)
        attach(app, "Analysis — awaiting model")
        app.buttons["analysis.attempts"].tap()
        XCTAssertTrue(app.staticTexts["Demo completed"].exists)
        XCTAssertTrue(app.staticTexts["Model not connected"].exists)
        attach(app, "Analysis — attempt history")
        app.terminate()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-persistentUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        app.buttons["home.profile"].tap()
        reveal(app.buttons["profile.baseline"], in: app)
        app.buttons["profile.baseline"].tap()
        XCTAssertTrue(app.buttons["baseline.version.3"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Active · version 2"].exists)
        app.swipeUp()
        app.buttons["baseline.clear"].tap()
        XCTAssertTrue(app.staticTexts["baseline.empty"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        reveal(app.buttons["profile.analysis"], in: app)
        app.buttons["profile.analysis"].tap()
        app.buttons["analysis.recording"].firstMatch.tap()
        XCTAssertEqual(app.staticTexts["analysis.state"].label, "Model not connected")
        app.buttons["analysis.retry"].tap()
        expectation(for: NSPredicate(format: "label == %@", "Baseline needed"), evaluatedWith: app.staticTexts["analysis.state"])
        waitForExpectations(timeout: 5)
    }

    @MainActor private func reveal(_ button: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !button.isHittable {
            if button.frame.minY < app.scrollViews.firstMatch.frame.minY { app.swipeDown() }
            else { app.swipeUp() }
        }
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
