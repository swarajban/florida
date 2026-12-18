import XCTest

final class TaskCompletionSmokeTests: XCTestCase {
    @MainActor
    func testDoneRemovesTaskAndOffersUndo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-demoData", "YES", "-uiTab", "tasks", "-uiTaskDateDemo", "YES",
            "-uiTaskDateSelectionDemo", "YES", "-demoNow", "2026-11-13T17:00:00Z",
        ]
        app.launch()
        addTeardownBlock { @MainActor [weak self] in
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "iphone-completion-state"
            attachment.lifetime = .keepAlways
            self?.add(attachment)
            app.terminate()
        }
        let row = app.buttons["tasks-row-date-updated"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 1.05, dy: 0.5))
        start.press(forDuration: 0.01, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        let removed = row.waitForNonExistence(timeout: 5)
        if !removed {
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "iphone-completion-assertion"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            print("Leading swipe left row at \(row.frame); Done button exists: \(app.buttons["Done"].exists)")
        }
        XCTAssertTrue(removed, "A full leading swipe should complete the task")
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.exists)
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3))
    }
}
