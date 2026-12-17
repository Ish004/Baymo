import XCTest

/// Opt-in integration with VestSimulator running on a SECOND simulator/device.
/// TEST_RUNNER_ECG_EXTERNAL_SIMULATOR_UI=1, port 31415, pairing code 123456.
final class ExternalSimulatorUITests: XCTestCase {
    @MainActor
    func testPairRecordAndReadExternalSignalInHistory() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ECG_EXTERNAL_SIMULATOR_UI"] == "1", "Start VestSimulator on another iPhone before running this integration test.")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipSetup"]
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        app.buttons["home.profile"].tap()
        let sourceSettings = app.buttons["Recording source"]
        for _ in 0..<5 where !sourceSettings.isHittable { app.swipeUp() }
        sourceSettings.tap()
        app.buttons["source.wifi"].tap()
        app.buttons["simulator.open"].tap()
        let code = app.textFields["simulator.code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.tap(); code.typeText("123456")
        // Bonjour discovery exercises the same path used between physical iPhones.
        let peer = app.buttons["simulator.peer"].firstMatch
        XCTAssertTrue(peer.waitForExistence(timeout: 15))
        peer.tap()
        XCTAssertTrue(app.buttons["Disconnect"].waitForExistence(timeout: 15))
        attach(app, "Simulator — paired with second iPhone")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 10))
        attach(app, "Simulator — live electrodes")
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["recording.savedTitle"].exists)
        XCTAssertTrue(app.staticTexts["Test recording"].exists)
        XCTAssertFalse(app.staticTexts["No change"].exists)
        attach(app, "Simulator — raw ECG saved without analysis")
        app.buttons["result.done"].tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.historyStatus("Recording saved").waitForExistence(timeout: 5))
        attach(app, "Simulator — recording in History")
    }
    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
}
