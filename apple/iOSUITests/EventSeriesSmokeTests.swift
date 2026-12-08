import XCTest

final class EventSeriesSmokeTests: XCTestCase {
    @MainActor
    func testEditsSeriesFromGuestEvent() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiEventSeriesFixture", "YES", "-uiAppearance", "light",
                               "-demoNow", "2026-11-18T16:30:00Z", "-uiTab", "agenda", "-uiSheet", "event"]
        addTeardownBlock {
            self.capture(app, "iphone-series-end")
            app.terminate()
        }
        app.launch()
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let field = app.textFields["event-editor-title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Review".count) + "Revised series")
        let note = app.staticTexts["Saving sends updates to 1 guest."]
        XCTAssertTrue(note.waitForExistence(timeout: 4))
        let noteFrame = note.frame
        app.navigationBars.buttons["Save"].tap()
        let all = app.buttons["All Events"]
        let hasOptions = all.waitForExistence(timeout: 5) && app.buttons["This Event"].exists
        capture(app, "iphone-series-scope")
        print("iPhone series scope: all exists=\(all.exists), frame=\(all.exists ? all.frame : .zero); note frame=\(noteFrame)")
        XCTAssertTrue(hasOptions)
        all.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        app.navigationBars.buttons["Done"].tap()
        let peer = app.buttons["agenda-event-demo-event-series-peer"]
        let revised = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Revised series"), object: peer)
        XCTAssertEqual(XCTWaiter.wait(for: [revised], timeout: 5), .completed)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
