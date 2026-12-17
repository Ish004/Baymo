import XCTest

final class HomeActionsUITests: XCTestCase {
    @MainActor
    func testCompactClinicSyncSheet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-skipSetup", "-sampleClinicLinked"]
        addUIInterruptionMonitor(withDescription: "Local network") { alert in
            if alert.buttons["Allow"].exists { alert.buttons["Allow"].tap(); return true }
            return false
        }
        app.launch()
        XCTAssertTrue(app.buttons["home.profile"].waitForExistence(timeout: 10))
        app.buttons["home.profile"].tap()
        let sync = app.buttons["profile.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
        for _ in 0..<3 where !sync.isHittable { app.swipeUp() }
        sync.tap()
        let code = app.staticTexts["clinic.syncCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Sync with Doctors"].exists)
        XCTAssertGreaterThan(code.frame.minY, app.frame.height / 2)
        attach(app, name: "Sync — compact code sheet")
        XCTAssertTrue(app.staticTexts["clinic.syncExpiry"].exists)
        // The code renews itself; there is no New Code or Stop button.
        XCTAssertFalse(app.buttons["clinic.newCode"].exists)
        XCTAssertFalse(app.buttons["clinic.stopSync"].exists)
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
    }

    @MainActor
    func testHistorySwipesWeeksAndMonthsWithoutChangingTheWrongDay() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-skipSetup"]
        app.launch()
        app.tabButton("tab.history").tap()
        let strip = app.scrollViews["history.weekStrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        func assertSelected(_ date: Date) {
            let day = app.buttons["history.day.\(formatter.string(from: date))"]
            XCTAssertTrue(day.wait(for: \.isSelected, toEqual: true, timeout: 5))
        }
        assertSelected(today)
        strip.swipeRight()
        assertSelected(calendar.date(byAdding: .day, value: -7, to: today)!)
        strip.swipeLeft()
        assertSelected(today)
        strip.swipeLeft()
        assertSelected(calendar.date(byAdding: .day, value: 7, to: today)!)
        app.buttons["history.previousWeek"].tap()
        assertSelected(today)
        app.buttons["history.previousWeek"].tap()
        app.buttons["history.previousWeek"].tap()
        assertSelected(calendar.date(byAdding: .day, value: -14, to: today)!)
        app.buttons["history.today"].tap()
        assertSelected(today)
        attach(app, name: "Calendar — weekly swipe and Today")

        app.buttons["history.calendar"].tap()
        let title = app.buttons["calendar.monthTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        app.buttons["calendar.monthDone"].tap()
        let initialMonth = title.label
        app.buttons["calendar.previousMonth"].tap()
        let changedMonth = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", initialMonth), object: title)
        XCTAssertEqual(XCTWaiter.wait(for: [changedMonth], timeout: 5), .completed)
        app.buttons["calendar.nextMonth"].tap()
        let backToInitial = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", initialMonth), object: title)
        XCTAssertEqual(XCTWaiter.wait(for: [backToInitial], timeout: 5), .completed)
        app.buttons["calendar.previousMonth"].tap()
        attach(app, name: "Calendar — month after swipe")
        // The 15th of last month. (date(bySetting:) would find the next 15th, which can be this month.)
        let previous = calendar.date(byAdding: .month, value: -1, to: today)!
        let picked = calendar.date(byAdding: .day, value: 14, to: calendar.dateInterval(of: .month, for: previous)!.start)!
        let pickedDay = Self.calendarDay(picked, in: app)
        XCTAssertTrue(pickedDay.waitForExistence(timeout: 5))
        pickedDay.tap()
        assertSelected(picked)
        strip.swipeLeft()
        assertSelected(calendar.date(byAdding: .day, value: 7, to: picked)!)
        attach(app, name: "Calendar — selected date after month jump")
    }

    @MainActor
    func testHomeActionsRemainVisibleWithoutScrolling() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-skipSetup", "-forceDue"]
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        // A banner pushes everything down: the card keeps its height and Today scrolls to the tiles.
        let card = app.buttons["home.start"]
        let cardHeight = card.frame.height
        let journal = app.buttons["home.journal"]
        scrollTo(journal, in: app)
        app.scrollViews["home.scroll"].swipeDown()
        for id in ["home.followUp.dismiss", "home.journalBanner.dismiss"] where app.buttons[id].exists {
            app.buttons[id].tap()
        }
        XCTAssertEqual(card.frame.height, cardHeight, accuracy: 1, "The check card never shrinks")
        // With no banner, everything fits above the tab bar.
        let before = journal.frame
        for id in ["home.start", "home.noteSign", "home.journal"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.isHittable)
            XCTAssertLessThanOrEqual(button.frame.maxY, app.tabBars.firstMatch.frame.minY)
        }
        // Dragging across Today only bounces it: it never starts a check, and everything settles back.
        swipeHomeBackground(app, up: true)
        swipeHomeBackground(app, up: false)
        XCTAssertFalse(app.buttons["signal.start"].waitForExistence(timeout: 2), "A drag must not start a check")
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in abs(journal.frame.minY - before.minY) < 2 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed)
        attach(app, name: "Home — fixed layout")
        journal.tap()
        XCTAssertTrue(app.buttons["journal.close"].waitForExistence(timeout: 5))
        app.buttons["journal.close"].tap()
        app.buttons["home.noteSign"].tap()
        XCTAssertTrue(app.buttons["noteSign.cancel"].waitForExistence(timeout: 5))
        app.buttons["noteSign.cancel"].tap()
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLargeTextActionsAndJournal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-skipSetup", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 10))
        // Large text makes Today taller than the screen, so it scrolls to every action.
        assertShortcuts(app)
        scrollTo(app.buttons["home.journal"], in: app)
        attach(app, name: "Today — large text")
        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.buttons["journal.close"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["journal.addActivity"].isHittable)
        attach(app, name: "Journal — large text")
    }

    @MainActor
    func testFixedActionsAndSeparateNoteForms() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-skipSetup", "-forceDue"]
        app.launch()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        assertShortcuts(app)
        XCTAssertFalse(app.scrollViews["history.weekStrip"].exists)
        XCTAssertFalse(app.otherElements["home.today"].exists)
        let emergency = app.tabButton("toolbar.emergency")
        let today = app.tabButton("tab.today")
        XCTAssertTrue(app.tabBars.firstMatch.exists, "The tab bar is a native system control")
        XCTAssertTrue(emergency.isHittable)
        XCTAssertGreaterThan(emergency.frame.minX, app.tabButton("tab.history").frame.maxX)
        XCTAssertLessThan(abs(emergency.frame.midY - today.frame.midY), 12)
        emergency.tap()
        XCTAssertTrue(app.staticTexts["emergency.title"].waitForExistence(timeout: 5))
        app.buttons["emergency.done"].tap()
        attach(app, name: "Home — ECG")
        app.swipeUp()
        assertShortcuts(app)

        app.buttons["home.journal"].tap()
        XCTAssertTrue(app.navigationBars["Rakha's Activity Journal"].waitForExistence(timeout: 5))
        app.buttons["journal.addActivity"].tap()
        app.buttons["activityChoice.Breakfast"].tap()
        XCTAssertFalse(app.buttons["symptom.tiresQuickly"].exists)
        let note = app.activityNoteField()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("A quiet afternoon at home")
        app.buttons["activity.save"].tap()
        app.buttons["activityChoices.done"].tap()
        XCTAssertTrue(app.buttons["journal.close"].waitForExistence(timeout: 5))
        app.buttons["journal.close"].tap()
        XCTAssertTrue(app.buttons["home.journal"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "A quiet afternoon at home")).firstMatch.exists)
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.scrollViews["history.weekStrip"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "A quiet afternoon at home")).firstMatch.exists)
        attach(app, name: "History — week")
        app.tabButton("tab.today").tap()

        app.buttons["home.noteSign"].tap()
        XCTAssertTrue(app.navigationBars["Log symptoms"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["symptom.tiresQuickly"].exists)
        app.buttons["noteSign.cancel"].tap()
        XCTAssertTrue(app.navigationBars["Log symptoms"].wait(for: \.exists, toEqual: false, timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        assertShortcuts(app)
        // Start by tapping the illustration, well outside the arrow affordance.
        scrollTo(app.buttons["home.start"], in: app)
        app.buttons["home.start"].coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).tap()
        finishRecording(app)
        // ECG remains tappable after saving; a further check uses the same flow.
        if app.otherElements["home.hero.recording"].exists {
            app.buttons["home.start"].tap()
            finishRecording(app)
        }
        XCTAssertTrue(app.otherElements["home.hero.recording"].waitForExistence(timeout: 5))
        XCTAssertTrue((app.buttons["home.start"].value as? String)?.contains("Done for today") == true)
        assertShortcuts(app)
        app.swipeDown()
        attach(app, name: "Home — after checks")
        scrollTo(app.buttons["home.journal"], in: app)
        app.buttons["home.journal"].coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).tap()
        XCTAssertTrue(app.navigationBars["Rakha's Activity Journal"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testHistoryCalendarSelectionAndReturnToToday() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testSimulatedVest", "-skipSetup", "-auditHome", "first"]
        app.launch()
        app.tabButton("tab.history").tap()
        XCTAssertTrue(app.scrollViews["history.weekStrip"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.scrollViews["calendar.monthPages"].exists)
        XCTAssertFalse(app.buttons["home.profile"].exists)
        app.buttons["history.calendar"].tap()
        XCTAssertTrue(app.navigationBars["Calendar"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.profile"].exists)
        attach(app, name: "History — calendar")
        app.buttons["calendar.previousMonth"].tap()
        let lastMonth = Calendar.current.dateInterval(of: .month, for: Calendar.current.date(byAdding: .month, value: -1, to: Date.now)!)!.start
        let date = Calendar.current.date(byAdding: .day, value: 14, to: lastMonth)!
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        let day = Self.calendarDay(date, in: app)
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        day.tap()
        XCTAssertTrue(app.buttons["history.today"].waitForExistence(timeout: 5))
        let selected = "history.day.\(formatter.string(from: date))-15"
        XCTAssertTrue(app.buttons[selected].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[selected].isSelected)
        attach(app, name: "History — selected day")
        app.buttons["history.today"].tap()
        XCTAssertTrue(app.staticTexts["history.selectedDay"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["history.selectedDay"].label.hasPrefix("Today"))
        XCTAssertFalse(app.buttons["home.profile"].exists)
        app.tabButton("toolbar.emergency").tap()
        XCTAssertTrue(app.buttons["emergency.done"].waitForExistence(timeout: 5))
        app.buttons["emergency.done"].tap()
        XCTAssertTrue(app.scrollViews["history.weekStrip"].waitForExistence(timeout: 5))
        app.tabButton("tab.today").tap()
        app.buttons["home.profile"].tap()
        XCTAssertTrue(app.navigationBars["Rakha Wijaya"].waitForExistence(timeout: 5))
        attach(app, name: "Profile — shared background")
    }

    @MainActor
    private func finishRecording(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        Thread.sleep(forTimeInterval: 0.6) // Wait for the full-screen presentation to settle.
        XCTAssertTrue(app.buttons["signal.start"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["signal.start"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["signal.start"].tap()
        XCTAssertTrue(app.buttons["result.done"].waitForExistence(timeout: 20))
        app.buttons["result.done"].tap()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 5))
    }

    @MainActor
    private static func calendarDay(_ date: Date, in app: XCUIApplication) -> XCUIElement {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return app.buttons["calendar.day.\(formatter.string(from: date))"]
    }

    @MainActor
    private func swipeHomeBackground(_ app: XCUIApplication, up: Bool) {
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.3))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.7))
        (up ? bottom : top).press(forDuration: 0.05, thenDragTo: up ? top : bottom)
    }

    @MainActor
    private func assertShortcuts(_ app: XCUIApplication) {
        XCTAssertEqual(app.otherElements["home.quickActions"].buttons.count, 2)
        for id in ["home.start", "home.noteSign", "home.journal"] {
            scrollTo(app.buttons[id], in: app)
            XCTAssertTrue(app.buttons[id].isHittable, "Available in Today: \(id)")
        }
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        // Today scrolls when a banner or large text pushes the tiles under the tab bar.
        let tabBarTop = app.tabBars.firstMatch.frame.minY
        for _ in 0..<4 where !element.isHittable || element.frame.maxY > tabBarTop {
            app.scrollViews["home.scroll"].swipeUp()
        }
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 5), "Home actions must be reachable on Today")
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
