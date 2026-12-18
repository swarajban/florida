import XCTest

final class MenuBarTests: XCTestCase {
    @MainActor
    func testMiniMonthOpensDateInMainWindow() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 8))!
        let target = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22))!
        let end = calendar.date(byAdding: .day, value: 2, to: target)!
        app.launchArguments = ["-demoData", "YES", "-uiMenuBarFixture", "YES", "-uiAppearance", "light",
                               "-demoNow", ISO8601DateFormatter().string(from: now)]
        addTeardownBlock {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "mac-menu-bar-smoke-end"
            self.add(shot)
            app.terminate()
        }
        app.launch()

        let host = app.windows.containing(.staticText, identifier: "menu-bar-month-title").firstMatch
        let month = host.staticTexts["menu-bar-month-title"]
        let agenda = host.staticTexts["menu-bar-agenda-title"]
        let date = host.buttons[target.formatted(.dateTime.weekday(.wide).month(.wide).day().year())]
        let hasColumns = month.waitForExistence(timeout: 8) && agenda.exists && date.exists
        let expectedMonth = now.formatted(.dateTime.month(.wide).year())
        let correctLayout = hasColumns && month.value as? String == expectedMonth && agenda.frame.maxX < month.frame.minX
        if !correctLayout {
            capture(app, "mac-menu-bar-columns-assertion")
            print("Menu bar: host=\(host.exists) month=\(month.exists ? String(describing: month.value) : "missing") "
                  + "agenda=\(agenda.exists) date=\(date.exists) frames=\(agenda.frame),\(month.frame)")
        }
        XCTAssertTrue(correctLayout)

        let range = app.staticTexts["calendar-range-title"]
        let mainWindow = app.windows.containing(.staticText, identifier: "calendar-range-title").firstMatch
        mainWindow.buttons[XCUIIdentifierCloseWindow].click()
        let closed = range.waitForNonExistence(timeout: 5)
        if !closed {
            capture(app, "mac-menu-bar-close-assertion")
            print("Main window did not close: frame=\(mainWindow.frame), host=\(host.exists)")
        }
        XCTAssertTrue(closed)
        capture(host, "mac-menu-bar-popover")

        date.click()
        let expectedRange = "\(target.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(.dateTime.day())), \(end.formatted(.dateTime.year()))"
        let jumped = range.waitForExistence(timeout: 8) && range.value as? String == expectedRange && !host.exists
        if !jumped {
            capture(app, "mac-menu-bar-navigation-assertion")
            print("Menu bar date click: host=\(host.exists) range=\(range.exists ? String(describing: range.value) : "missing") expected=\(expectedRange)")
        }
        XCTAssertTrue(jumped)
    }

    private func capture(_ element: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: element.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
