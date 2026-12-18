import XCTest

final class TaskCompletionSmokeTests: XCTestCase {
    @MainActor
    func testSpaceCompletesOnceAndSelectsNextTask() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-demoData", "YES", "-uiAppearance", "light", "-uiEditorDiagnostics", "YES", "-uiHeldKeyDiagnostics", "YES",
            "-uiTaskDateDemo", "YES", "-uiTaskDateSelectionDemo", "YES", "-demoNow", "2026-11-13T17:00:00Z",
            "-joy.completionSound", "YES", "-joy.completionBloom", "YES",
        ]
        app.launch()
        addTeardownBlock { @MainActor [weak self] in
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "mac-completion-state"
            attachment.lifetime = .keepAlways
            self?.add(attachment)
            app.terminate()
        }

        let first = app.descendants(matching: .any)["task-row-date-updated"].firstMatch
        let next = app.descendants(matching: .any)["task-row-date-other"].firstMatch
        let diagnostics = app.staticTexts["editor-diagnostics"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        for key in ["g", "t", "g", "g"] { app.typeKey(key, modifierFlags: []) }
        XCTAssertTrue(first.label.hasPrefix("Selected task"), first.debugDescription)

        let clip = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov")
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-v", "-V", "5", "-x", clip.path]
        var captureStarted = false
        do {
            let recordings = FileManager.default.homeDirectoryForCurrentUser.appending(
                path: "Library/Group Containers/group.com.apple.screencapture/ScreenRecordings", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: recordings, withIntermediateDirectories: true)
            try capture.run()
            captureStarted = true
        } catch {
            print("Mac completion recording did not start: \(error)")
        }
        func saveClip() {
            guard captureStarted else { return }
            captureStarted = false
            capture.waitUntilExit()
            defer { try? FileManager.default.removeItem(at: clip) }
            if capture.terminationStatus == 0, let data = try? Data(contentsOf: clip), !data.isEmpty {
                let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "com.apple.quicktime-movie")
                attachment.name = "mac-task-completion.mov"
                attachment.lifetime = .keepAlways
                add(attachment)
            } else {
                print("Mac completion recording produced no movie (screencapture exit \(capture.terminationStatus))")
            }
        }
        defer { saveClip() }
        if capture.isRunning { Thread.sleep(forTimeInterval: 0.75) }

        app.typeKey(.space, modifierFlags: [])
        let immediate = app.staticTexts["completion-immediate-selection"]
        XCTAssertEqual(immediate.value as? String, "date-other", "Select the next task before the exit starts")
        XCTAssertTrue(next.label.hasPrefix("Selected task"), next.debugDescription)
        XCTAssertTrue(first.waitForNonExistence(timeout: 3))
        XCTAssertEqual(diagnostics.value as? String,
                       "taskWrites=1 queueChanges=1 sounds=1 pendingRows=1 syncApplied=false")
        saveClip()

        app.typeKey("z", modifierFlags: [])
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        app.buttons["inject-held-space"].click()
        XCTAssertTrue(app.staticTexts["held-key-finished-space"].waitForExistence(timeout: 4))
        XCTAssertEqual(diagnostics.value as? String,
                       "taskWrites=3 queueChanges=3 sounds=2 pendingRows=1 syncApplied=false")
        XCTAssertTrue(next.exists, "Key repeat must not complete the newly selected task")
    }
}
