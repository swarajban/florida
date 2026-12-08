import XCTest

final class EventSeriesSmokeTests: XCTestCase {
    @MainActor
    func testEditsSeriesFromGuestEvent() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiEventSeriesFixture", "YES", "-uiAppearance", "light",
                               "-demoNow", "2026-11-18T16:30:00Z"]
        addTeardownBlock {
            self.capture(app, "mac-series-end")
            app.terminate()
        }
        app.launch()
        let first = app.buttons["grid-event-demo-event-design"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.click()
        app.typeKey("e", modifierFlags: .shift)
        let field = app.textFields["event-editor-title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        app.typeKey("a", modifierFlags: .command)
        field.typeText("Revised series")
        let note = app.staticTexts["Saving sends updates to 1 guest."]
        XCTAssertTrue(note.waitForExistence(timeout: 4))
        let noteFrame = note.frame
        app.sheets.buttons["Save"].click()
        let window = app.windows.firstMatch
        let all = window.buttons["All Events"]
        let hasOptions = all.waitForExistence(timeout: 5) && window.buttons["This Event"].exists
        capture(app, "mac-series-scope")
        print("Mac series scope: all exists=\(all.exists), frame=\(all.exists ? all.frame : .zero); note frame=\(noteFrame)")
        XCTAssertTrue(hasOptions)
        all.click()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        let peer = app.buttons["grid-event-demo-event-series-peer"]
        let revised = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Revised series"), object: peer)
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
