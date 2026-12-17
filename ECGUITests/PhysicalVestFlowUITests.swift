import XCTest

/// Opt-in: run prepare on the simulator phone, then the flow on the patient phone.
/// Uses real CoreBluetooth and a separate persistent ECG-UITests.store; no generated source.
final class PhysicalVestFlowUITests: XCTestCase {
    @MainActor
    func testClosingConnectionSheetPreservesResultNavigation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-persistentUITesting", "-resetTestData", "-testExternalFlow", "-testSimulatedVest", "-testConnectionSheet", "-testDemoResult", "savedOnly", "-forceDue"]
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["bluetooth.next"].waitForExistence(timeout: 10))
        app.buttons["bluetooth.next"].tap()
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 45))
        attach(app, "Result after dismissing connection sheet")
    }

    @MainActor
    func testPrepareSimulatorPhone() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ECG_PHYSICAL_BLE_UI"] == "1")
        continueAfterFailure = false
        let vest = XCUIApplication(bundleIdentifier: "com.danilmasnaviev.VestSimulator")
        vest.launch()
        vest.segmentedControls["vest.link"].buttons["Bluetooth"].tap()
        allowBluetooth()
        XCTAssertTrue(vest.staticTexts["Advertising as VestSim"].waitForExistence(timeout: 15))
        attach(vest, "Physical Bluetooth — simulator advertising")
        // XCTest terminates this app at teardown. Relaunch it using devicectl
        // with -simulatorBluetoothAutoStart before the patient-phone test.
    }

    @MainActor
    func testSimulatorResumesBluetoothAfterBackground() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ECG_PHYSICAL_BLE_UI"] == "1")
        continueAfterFailure = false
        let vest = XCUIApplication(bundleIdentifier: "com.danilmasnaviev.VestSimulator")
        vest.launchArguments = ["-simulatorBluetoothAutoStart"]
        vest.launch()
        allowBluetooth()
        XCTAssertTrue(vest.staticTexts["Advertising as VestSim"].waitForExistence(timeout: 15))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(vest.wait(for: .runningBackground, timeout: 5))
        vest.activate()
        XCTAssertTrue(vest.staticTexts["Advertising as VestSim"].waitForExistence(timeout: 15))
        attach(vest, "Physical Bluetooth — advertising after foreground")
    }

    @MainActor
    func testConnectRecordResultAndHistoryAfterRelaunch() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ECG_PHYSICAL_BLE_UI"] == "1")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-persistentUITesting", "-resetTestData", "-testExternalFlow", "-forceDue"]
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 15))
        app.buttons["home.start"].tap()
        app.buttons["session.connectionSettings"].tap()
        XCTAssertTrue(app.buttons["bluetooth.scan"].waitForExistence(timeout: 10))
        app.buttons["bluetooth.scan"].tap()
        allowBluetooth()
        XCTAssertTrue(app.buttons["bluetooth.confirmConnect"].waitForExistence(timeout: 25))
        attach(app, "Physical Bluetooth — discovered vest")
        app.buttons["bluetooth.confirmConnect"].tap()
        XCTAssertTrue(app.buttons["bluetooth.next"].waitForExistence(timeout: 15))
        attach(app, "Physical Bluetooth — connected")
        app.buttons["bluetooth.next"].tap()
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 15))
        attach(app, "Physical Bluetooth — live electrode status")
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.staticTexts["session.timer"].waitForExistence(timeout: 5))
        attach(app, "Physical Bluetooth — recording")
        if app.staticTexts["recording.complete.title"].waitForExistence(timeout: 40) {
            attach(app, "Physical Bluetooth — Recording Complete")
        }
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.staticTexts["recording.savedTitle"].exists)
        XCTAssertFalse(app.staticTexts["Demo · no ML analysis"].exists)
        attach(app, "Physical Bluetooth — saved result")
        app.buttons["result.done"].tap()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.buttons.matching(identifier: "history.row").firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "history.row").count, 1)
        attach(app, "Physical Bluetooth — History")
        app.terminate()
        app.launchArguments = ["-uiTesting", "-persistentUITesting", "-testExternalFlow"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.history"].waitForExistence(timeout: 15))
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.buttons.matching(identifier: "history.row").firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "history.row").count, 1)
        app.buttons.matching(identifier: "history.row").firstMatch.tap()
        XCTAssertTrue(app.buttons["recording.fullSignal"].waitForExistence(timeout: 10))
        app.buttons["recording.fullSignal"].tap()
        attach(app, "Physical Bluetooth — reopened saved ECG")
    }

    @MainActor private func allowBluetooth() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "OK", "Разрешить", "ОК"])).firstMatch
        if allow.waitForExistence(timeout: 4) { allow.tap() }
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
