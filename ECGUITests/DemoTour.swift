import XCTest

/// Not a test: a scripted walk through the everyday flow at a watchable pace, for screen recordings of the demo.
/// Runs only with RUN_DEMO_TOUR=1 (TEST_RUNNER_RUN_DEMO_TOUR=1 for xcodebuild). DEMO_TOUR_MARKS names a file that
/// gets the times the walk starts and ends, for trimming the recording.
final class DemoTour: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        if ProcessInfo.processInfo.environment["RUN_DEMO_TOUR"] != "1" {
            throw XCTSkip("The demo tour is for screen recordings. Set RUN_DEMO_TOUR=1 to run it.")
        }
        continueAfterFailure = false
    }

    @MainActor
    func testEverydayFlow() throws {
        app = XCUIApplication()
        // The demo child, real timings and visible taps. Not -uiTesting, which cuts the recording to 3 seconds.
        app.launchArguments = ["-skipSetup", "-showTouches", "-uiTesting", "-testSimulatedVest", "-testRealTime"]
        app.launch()
        XCTAssert(app.buttons["home.start"].waitForExistence(timeout: 20))
        mark("start")
        pause(1.5)

        // 1. An everyday check: the vest checks itself, then 20 seconds of recording, then the result.
        app.buttons["home.start"].tap()
        record()
        let done = app.buttons["result.done"]
        XCTAssert(done.waitForExistence(timeout: 90))
        pause(2)
        // A normal result keeps the ECG folded: one tap opens it.
        let showECG = app.descendants(matching: .any)["result.showECG"]
        for _ in 0..<3 where !showECG.isHittable { scroll(by: 250); pause(0.8) }
        if showECG.isHittable {
            showECG.tap()
            pause(2.5)
        }
        // The parent notes a sign and a few words using the shared form.
        app.buttons["result.addSymptoms"].tap()
        let sign = app.buttons["symptom.tiresQuickly"]
        for _ in 0..<4 where !sign.isHittable { scroll(by: 300); pause(0.8) }
        sign.tap()
        pause(1)
        let note = app.textViews["noteSign.note"].exists ? app.textViews["noteSign.note"] : app.textFields["noteSign.note"]
        if !note.isHittable { scroll(by: 200); pause(0.6) }
        note.tap()
        pause(0.5)
        note.typeText("Played outside before the check.")
        pause(1.5)
        app.saveSymptoms()
        XCTAssert(app.buttons["symptoms.savedDone"].waitForExistence(timeout: 5))
        app.buttons["symptoms.savedDone"].tap()
        done.tap()
        XCTAssert(app.buttons["home.noteSign"].waitForExistence(timeout: 10))
        pause(2)

        // 2. A note later on: the heart is racing. After Save the app offers a recording; not now.
        app.buttons["home.noteSign"].tap()
        XCTAssert(app.buttons["symptom.racingHeart"].waitForExistence(timeout: 5))
        pause(1.2)
        app.buttons["symptom.racingHeart"].tap()
        pause(1)
        app.saveSymptoms()
        let notNow = app.buttons["noteSign.notNow"]
        XCTAssert(notNow.waitForExistence(timeout: 10))
        pause(3)
        notNow.tap()
        XCTAssert(app.buttons["home.noteSign"].waitForExistence(timeout: 10))
        pause(2)

        // 3. History: today's recordings and the note.
        app.tabButton("tab.history").tap()
        pause(1.5)
        let today = Calendar.current.component(.day, from: .now)
        if app.buttons["calendar.day.\(today)"].exists {
            app.buttons["calendar.day.\(today)"].tap()
            pause(1.2)
        }
        scroll(by: 280)
        pause(2)
        scroll(by: -280)
        pause(1)

        // 4. Emergency help is always one tap away on Home.
        app.tabButton("tab.today").tap()
        pause(1.2)
        app.tabButton("toolbar.emergency").tap()
        pause(2)
        app.buttons["emergency.done"].tap()
        pause(1.5)
        mark("end")
    }

    /// From the start of a recording flow to the result: Get ready if it shows, the vest check, then recording.
    @MainActor
    private func record() {
        if app.buttons["ready.rested"].waitForExistence(timeout: 3) {
            for item in ["rested", "position", "calm", "deviceOn", "switchedOn"] where app.buttons["ready.\(item)"].exists {
                app.buttons["ready.\(item)"].tap()
                pause(0.4)
            }
        }
        let start = app.buttons["signal.start"]
        XCTAssert(start.waitForExistence(timeout: 30))
        pause(1.5)
        start.tap()
    }

    // MARK: - Helpers

    /// A slow drag that stops without a fling, so the screen moves by about `distance` points.
    @MainActor
    private func scroll(by distance: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: distance > 0 ? 0.7 : 0.3))
        let to = from.withOffset(CGVector(dx: 0, dy: -distance))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: XCUIGestureVelocity(500), thenHoldForDuration: 0.25)
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func daysAgo(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -days, to: Calendar.current.startOfDay(for: .now))!
    }

    private var thisMonday: Date {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar.dateInterval(of: .weekOfYear, for: .now)!.start
    }

    private func dayID(daysAgo days: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: daysAgo(days))
    }

    private func mark(_ name: String) {
        guard let path = ProcessInfo.processInfo.environment["DEMO_TOUR_MARKS"] else { return }
        let line = "\(name) \(Date.now.timeIntervalSince1970)\n"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            handle.closeFile()
        } else {
            FileManager.default.createFile(atPath: path, contents: Data(line.utf8))
        }
    }
}
