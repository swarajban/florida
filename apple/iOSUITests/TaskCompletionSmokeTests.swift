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
        row.press(forDuration: 0.6)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.exists)
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3))
    }
}
