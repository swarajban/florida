import XCTest

final class LaterSmokeTests: XCTestCase {
    @MainActor
    func testLaterTabShowsReaderProgress() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiLaterFixture", "YES", "-uiReaderFixture", "YES",
            "-uiLaterProgress", "YES", "-uiTab", "agenda", "-uiAppearance", "light"]
        app.launch()
        addTeardownBlock { @MainActor in
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Later reading progress"
            shot.lifetime = .keepAlways
            self.add(shot)
        }
        app.tabBars.buttons["Later"].tap()
        let story = element("later-item-test-story", in: app)
        assertVisible(story, in: app)
        XCTAssertTrue(story.label.contains("Unread"), story.label)
        story.tap()
        let footer = app.staticTexts["later-reader-progress"]
        XCTAssertTrue(footer.waitForExistence(timeout: 5))
        let start = footer.label
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let place = footer.label
        XCTAssertNotEqual(place, start)
        let percent = place.prefix(while: \.isNumber)
        app.buttons["Close reader"].tap()
        XCTAssertTrue(story.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(story.label.contains("Started · \(percent)%"), "Reader: \(place); row: \(story.label)")
        element("later-favorites", in: app).tap()
        assertVisible(element("later-item-test-archive", in: app), in: app)
        XCTAssertTrue(story.label.contains("Started · \(percent)%"), story.label)
    }

    @MainActor
    func testReaderOrganizesLater() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiLaterFixture", "YES", "-uiReaderFixture", "YES",
            "-uiLaterOrganization", "YES", "-uiTab", "tasks", "-uiSheet", "later", "-uiAppearance", "light"]
        app.launch()
        addTeardownBlock { @MainActor in
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Later favorites"
            shot.lifetime = .keepAlways
            self.add(shot)
        }
        let story = element("later-item-test-story", in: app)
        assertVisible(story, in: app)
        story.tap()
        let edit = app.buttons["Edit labels"]
        assertVisible(edit, in: app)
        element("later-star-test-story", in: app).tap()
        edit.tap()
        let ai = app.buttons["AI"]
        assertVisible(ai, in: app)
        ai.tap()
        app.buttons["later-save-labels"].tap()
        XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["Close reader"].tap()
        let favorites = element("later-favorites", in: app)
        assertVisible(favorites, in: app)
        favorites.tap()
        assertVisible(element("later-item-test-archive", in: app), in: app)
        XCTAssertTrue(element("later-labels-test-story", in: app).label.contains("AI"))
    }

    @MainActor
    func testReaderTurnsPagesAndKeepsPlaceAfterChangingType() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiLaterFixture", "YES", "-uiReaderFixture", "YES",
            "-uiTab", "tasks", "-uiSheet", "later", "-uiAppearance", "light"]
        app.launch()
        addTeardownBlock { @MainActor in
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Later reader result"
            screenshot.lifetime = .keepAlways
            self.add(screenshot)
        }

        let story = element("later-item-test-story", in: app)
        assertVisible(story, in: app)
        story.tap()
        let progress = app.staticTexts["later-reader-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let start = progress.label
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let place = progress.label
        XCTAssertNotEqual(start, place, "Reader progress before/after right tap: \(start) / \(place)")
        let settings = app.buttons["Reading settings"]
        settings.tap()
        let font = element("later-reader-font", in: app)
        assertVisible(font, in: app)
        font.tap()
        let georgia = app.buttons["Georgia"]
        assertVisible(georgia, in: app)
        georgia.tap()
        XCTAssertEqual(font.value as? String, "Georgia")
        let done = app.buttons["Done"]
        done.tap()
        let close = app.buttons["Close reader"]
        let ready = close.wait(for: \.isEnabled, toEqual: true, timeout: 5)
        guard ready, close.isHittable, !done.exists, progress.label == place else {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Reading settings dismissal"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            XCTFail("Settings Done exists=\(done.exists); Close enabled=\(ready), exists=\(close.exists); "
                    + "reflow progress should remain \(place), actual \(progress.exists ? progress.label : "missing")")
            return
        }
        close.tap()
        let laterList = app.navigationBars["Later"]
        guard close.waitForNonExistence(timeout: 5), story.wait(for: \.isHittable, toEqual: true, timeout: 5),
              laterList.exists else {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Reader close assertion"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            let closeFrame = close.exists ? String(describing: close.frame) : "none"
            let closeValue = close.exists ? (close.value as? String ?? "none") : "none"
            let storyFrame = story.exists ? String(describing: story.frame) : "none"
            XCTFail("Close frame=\(closeFrame), value=\(closeValue); Later item frame=\(storyFrame), hittable=\(story.exists && story.isHittable); "
                    + "Later navigation visible=\(laterList.exists); settings Done exists=\(done.exists); progress exists=\(progress.exists)")
            return
        }
        story.tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 5) && progress.label == place, "Reopening should restore \(place)")
        XCTAssertEqual(settings.value as? String, "Georgia", "Reopening should preserve the selected font")
    }

    @MainActor
    func testLaterToolbarOpensQueue() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiLaterFixture", "YES",
            "-uiTab", "tasks", "-uiAppearance", "light"]
        app.launch()
        addTeardownBlock { @MainActor in
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Later toolbar result"
            screenshot.lifetime = .keepAlways
            self.add(screenshot)
        }

        let later = app.buttons["tasks-later-toolbar"]
        assertVisible(later, in: app)
        let header = XCTAttachment(screenshot: app.screenshot())
        header.name = "Tasks header with Later badge"
        header.lifetime = .keepAlways
        add(header)
        XCTAssertEqual(later.label, "Later, 1 unread")
        assertVisible(app.buttons["tasks-view-options"], in: app)
        later.tap()
        assertVisible(element("later-item-test-story", in: app), in: app)
    }

    @MainActor
    func testLaterQueueAndCatchUp() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiLaterFixture", "YES",
            "-uiTab", "tasks", "-uiAgendaMode", "list", "-uiAppearance", "light"]
        app.launch()
        addTeardownBlock { @MainActor in
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Later smoke"
            screenshot.lifetime = .keepAlways
            self.add(screenshot)
        }

        let later = element("tasks-later-link", in: app)
        assertVisible(later, in: app)
        XCTAssertEqual(later.value as? String, "1 unread")
        later.tap()
        let story = element("later-item-test-story", in: app)
        assertVisible(story, in: app)
        story.swipeRight()
        let markRead = app.buttons["Mark read"]
        assertVisible(markRead, in: app)
        markRead.tap()
        XCTAssertTrue(story.waitForNonExistence(timeout: 4))

        app.tabBars.buttons["Agenda"].tap()
        assertVisible(element("agenda-catch-up-test-catch-up", in: app), in: app)
    }

    @MainActor
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor
    private func assertVisible(_ element: XCUIElement, in app: XCUIApplication, line: UInt = #line) {
        let exists = element.waitForExistence(timeout: 5)
        guard exists, element.isHittable else {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Failed at line \(line)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            XCTFail("\(element): exists=\(exists), hittable=\(element.isHittable), frame=\(element.frame)", line: line)
            return
        }
    }
}
