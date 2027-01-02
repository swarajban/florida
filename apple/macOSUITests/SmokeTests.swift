import AppKit
import XCTest

/// Exercise the real window and keyboard route, not a second implementation of the screens.
/// Kept screenshots are exported from the result bundle by CI for light/dark visual review.
final class SmokeTests: XCTestCase {
    @MainActor
    func testOfflineLaterReader() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light", "-uiLaterFixture", "YES",
                               "-uiReaderFixture", "YES"]
        addTeardownBlock {
            print("Reader frames: \(app.windows.allElementsBoundByIndex.map(\.frame)); pages: \(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'reader-page-'")).allElementsBoundByIndex.map(\.identifier))")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "Reader final state"
            shot.lifetime = .keepAlways
            self.add(shot)
            app.terminate()
        }
        app.launch()
        XCTAssertTrue(app.staticTexts["calendar-range-title"].waitForExistence(timeout: 10))
        app.typeKey("g", modifierFlags: [])
        app.typeKey("l", modifierFlags: [])
        let search = app.textFields["later-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.click()
        search.typeText("ferry")
        let row = app.buttons["later-item-test-story"]
        XCTAssertTrue(app.buttons["later-item-test-story-two"].waitForNonExistence(timeout: 3))
        row.doubleClick()
        let reader = app.windows.containing(.button, identifier: "reader-back").firstMatch
        let first = app.staticTexts["reader-page-1"]
        let display = NSScreen.screens[0].frame
        XCTAssertTrue(first.waitForExistence(timeout: 5) && reader.frame == display, "Expected full screen \(display)")
        let nextSpread = app.staticTexts.matching(NSPredicate(format: "identifier IN %@", ["reader-page-2", "reader-page-3"])).firstMatch
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "The Night Ferry — Full Screen"
        shot.lifetime = .keepAlways
        add(shot)
        app.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertTrue(nextSpread.waitForExistence(timeout: 3))
        let second = app.staticTexts[nextSpread.identifier]
        app.typeKey(.leftArrow, modifierFlags: [])
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        app.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(second.waitForExistence(timeout: 3))
        app.buttons["reader-type"].click()
        app.buttons["reader-paper-Black"].click()
        _ = app.buttons["reader-paper-Black"].waitForNonExistence(timeout: 2)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(reader.waitForNonExistence(timeout: 4))
        XCTAssertTrue(search.value as? String == "ferry" && !app.buttons["later-item-test-story-two"].exists)
        app.buttons["later-read"].click()
        XCTAssertTrue(second.waitForExistence(timeout: 5) && reader.frame == display)
        capture(reader, "The Night Ferry — Black")
    }

    @MainActor
    func testLaterFavoritesAcrossHistory() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light", "-uiLaterFixture", "YES",
                               "-uiLaterOrganization", "YES"]
        addTeardownBlock {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Later history"
            shot.lifetime = .keepAlways
            self.add(shot)
            app.terminate()
        }
        app.launch()
        XCTAssertTrue(app.staticTexts["calendar-range-title"].waitForExistence(timeout: 10))
        app.typeKey("g", modifierFlags: [])
        app.typeKey("l", modifierFlags: [])
        let star = app.buttons["later-star-test-story"]
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.click()
        app.buttons["later-favorites"].click()
        XCTAssertTrue(app.buttons["later-item-test-archive"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["later-item-test-story"].exists && app.buttons["later-item-test-read"].exists)
        let search = app.textFields["later-search"]
        search.click()
        search.typeText("finance")
        XCTAssertTrue(star.waitForNonExistence(timeout: 5) && app.buttons["later-item-test-archive"].exists)
    }

    @MainActor
    func testDeclinedInviteLeavesPrimaryTaskWidth() {
        let app = XCUIApplication()
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 8, minute: 30))!
        app.launchArguments = ["-demoData", "YES", "-uiDeclinedInviteDemo", "YES", "-uiAppearance", "light",
                               "-demoNow", ISO8601DateFormatter().string(from: now)]
        let window = app.windows.firstMatch
        addTeardownBlock {
            self.capture(window, "mac-declined-invite")
            app.terminate()
        }
        app.launch()
        let invite = window.descendants(matching: .any)["grid-declined-demo-declined"].firstMatch
        let task = window.descendants(matching: .any)["grid-task-demo-block-keys"].firstMatch
        let found = invite.waitForExistence(timeout: 8) && task.exists
        let inviteFrame = found ? invite.frame : .zero
        let taskFrame = found ? task.frame : .zero
        let primary = taskFrame.width > inviteFrame.width * 2 && inviteFrame.width > 0
            && taskFrame.midY == inviteFrame.midY && taskFrame.maxX <= inviteFrame.minX
        if !found || !primary {
            capture(window, "mac-declined-invite-assertion")
            print("Declined invite: exists=\(invite.exists) frame=\(inviteFrame); task: exists=\(task.exists) frame=\(taskFrame)")
        }
        XCTAssertTrue(found)
        XCTAssertTrue(primary)
    }

    @MainActor
    func testQuickAddSavesLinkToLaterFromToolbar() {
        continueAfterFailure = false
        let app = launchEssentialFixture("mac-quick-add-later")
        let toolbar = app.buttons["later-toolbar"]
        XCTAssertTrue(toolbar.waitForExistence(timeout: 10))

        app.typeKey("c", modifierFlags: [])
        let input = app.textFields["palette-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let title = "Quick Add smoke story"
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setString("\(title) https://example.com/blog/smoke-story", forType: .string))
        input.typeKey("v", modifierFlags: .command)

        let save = app.buttons["quick-add-save-later"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(input.waitForNonExistence(timeout: 5))
        toolbar.click()
        let row = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    @MainActor
    func testLaterShortcutReadAndCatchUp() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light", "-uiLaterFixture", "YES"]
        addTeardownBlock {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "mac-later-catch-up"
            shot.lifetime = .keepAlways
            self.add(shot)
            app.terminate()
        }
        app.launch()
        XCTAssertTrue(app.staticTexts["calendar-range-title"].waitForExistence(timeout: 10))
        app.typeKey("g", modifierFlags: [])
        app.typeKey("l", modifierFlags: [])
        let link = app.buttons["later-item-test-story"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["later-mark-read"].isEnabled)
        app.typeKey("r", modifierFlags: [.command, .shift])
        XCTAssertTrue(link.waitForNonExistence(timeout: 5))
        app.buttons["later-close"].click()
        XCTAssertTrue(app.buttons["later-close"].waitForNonExistence(timeout: 5))
        app.typeKey("m", modifierFlags: .shift)
        let block = app.buttons["catch-up-block"]
        let showsBlockTitle = block.waitForExistence(timeout: 5) && block.label == "Catch up, 2 items"
        if !showsBlockTitle {
            capture(app.windows.firstMatch, "mac-later-month-assertion")
            print("Catch up month: exists=\(block.exists), label=\(block.exists ? block.label : "missing"), frame=\(block.frame)")
        }
        XCTAssertTrue(showsBlockTitle)
        block.click()
        let second = app.buttons["later-item-test-story-two"]
        let showsUnreadTitle = second.waitForExistence(timeout: 5) && second.label == "Another story for Later"
        if !showsUnreadTitle {
            capture(app.windows.firstMatch, "mac-later-popover-title-assertion")
            print("Catch up link: exists=\(second.exists), label=\(second.exists ? second.label : "missing"), blockFrame=\(block.frame)")
        }
        XCTAssertTrue(showsUnreadTitle)
        XCTAssertFalse(link.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "mac-later-popover"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["catch-up-mark-read-test-story-two"].click()
        let empty = app.staticTexts["catch-up-empty"]
        let showsEmptyPopover = empty.waitForExistence(timeout: 5)
        if !showsEmptyPopover {
            capture(app.windows.firstMatch, "mac-later-popover-assertion")
            print("Catch up popover: blockFrame=\(block.frame), emptyExists=\(empty.exists), windowFrame=\(app.windows.firstMatch.frame)")
        }
        XCTAssertTrue(showsEmptyPopover)
    }

    @MainActor
    func testCalendarOpensEventComposer() {
        continueAfterFailure = false
        let app = launchEssentialFixture("mac-essential-calendar")
        XCTAssertTrue(app.staticTexts["calendar-range-title"].waitForExistence(timeout: 10))
        app.typeKey("n", modifierFlags: [.command, .option])
        XCTAssertTrue(app.textFields["event-quick-add-input"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testQuickAddSavesOneTask() {
        continueAfterFailure = false
        let app = launchEssentialFixture("mac-essential-capture")
        XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 10))
        app.typeKey("c", modifierFlags: [])
        let input = app.textFields["palette-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let title = "Essential capture proof"
        input.typeText(title)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
    }

    @MainActor
    private func launchEssentialFixture(_ screenshot: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light"]
        addTeardownBlock {
            self.capture(app.windows.firstMatch, screenshot)
            app.terminate()
        }
        app.launch()
        return app
    }

    @MainActor
    func testQuickAddTriggerDeletionDismissesSuggestions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light"]
        app.launch()
        addTeardownBlock {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "quick-add-trigger-dismissal"
            attachment.lifetime = .keepAlways
            self.add(attachment)
            app.terminate()
        }
        XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
        app.typeKey("c", modifierFlags: [])
        let input = app.textFields["palette-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("Atlas press page audio clips #Engineering ^today !")
        let priority = app.buttons["smart-add-suggestion-!2"]
        XCTAssertTrue(priority.waitForExistence(timeout: 5))
        app.typeKey(.delete, modifierFlags: [])
        print("After Backspace: text=\(input.value ?? "nil"), priority=\(priority.exists), frame=\(input.frame)")
        XCTAssertTrue(priority.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["esc to dismiss suggestions"].exists)
        input.typeText("!")
        XCTAssertTrue(priority.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(priority.waitForNonExistence(timeout: 5))
        app.typeKey("a", modifierFlags: .command)
        input.typeText("Task #")
        let category = app.buttons["smart-add-suggestion-#demo-eng"]
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(category.waitForNonExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Task ")
    }

    @MainActor
    func testTaskSourceCaptureAndEditing() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance, "-uiRecordSourceOpens", "YES"]
            app.launch()
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
            app.typeKey("c", modifierFlags: [])
            let input = app.textFields.firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("https://github.com/owner/repo/pull/123")
            let sourcePreview = app.staticTexts["quick-add-source-title"]
            XCTAssertTrue(sourcePreview.waitForExistence(timeout: 5))
            XCTAssertEqual(sourcePreview.value as? String, "PR #123 in owner/repo")
            XCTAssertTrue(app.buttons["quick-add-remove-source"].exists)
            capture(app.windows.firstMatch, "task-source-capture-\(appearance)")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            let row = app.staticTexts["PR #123 in owner/repo"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(row.isHittable)
            app.typeKey("g", modifierFlags: [])
            app.typeKey("s", modifierFlags: [])
            XCTAssertTrue(app.staticTexts["Opened source: https://github.com/owner/repo/pull/123"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.sheets.firstMatch.exists)
            app.typeKey("k", modifierFlags: .command)
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Open task source")
            XCTAssertTrue(app.staticTexts["Open task source"].exists)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Opened source: https://github.com/owner/repo/pull/123"].exists)
            row.doubleClick()
            let url = app.textFields["task-source-url"]
            XCTAssertTrue(url.waitForExistence(timeout: 5))
            XCTAssertEqual(url.value as? String, "https://github.com/owner/repo/pull/123")
            XCTAssertTrue(app.buttons["task-open-source"].exists)
            app.buttons["task-open-source"].click()
            url.click()
            app.typeKey("a", modifierFlags: .command)
            url.typeText("https://linear.app/team/issue/ABC-12/fix")
            let sourceTitle = app.textFields["task-source-title"]
            sourceTitle.click()
            app.typeKey("a", modifierFlags: .command)
            sourceTitle.typeText("Original issue")
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey("i", modifierFlags: [])
            let pinnedSearch = app.textFields["task-pinned-start-search"]
            XCTAssertTrue(pinnedSearch.waitForExistence(timeout: 5))
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(pinnedSearch.waitForNonExistence(timeout: 5))
            sourceTitle.click()
            capture(app.windows.firstMatch, "task-source-editor-\(appearance)")
            XCTAssertTrue(app.buttons["Save"].isHittable)
            app.buttons["Save"].click()
            XCTAssertTrue(url.waitForNonExistence(timeout: 5))
            app.typeKey("z", modifierFlags: [])
            row.doubleClick()
            XCTAssertTrue(url.waitForExistence(timeout: 5))
            XCTAssertEqual(url.value as? String, "https://github.com/owner/repo/pull/123")
            XCTAssertEqual(sourceTitle.value as? String, "PR #123 in owner/repo")
            url.click()
            app.typeKey("a", modifierFlags: .command)
            url.typeText("https://linear.app/team/issue/ABC-12/fix")
            sourceTitle.click()
            app.typeKey("a", modifierFlags: .command)
            sourceTitle.typeText("Original issue")
            app.buttons["Save"].click()
            XCTAssertTrue(url.waitForNonExistence(timeout: 5))
            row.doubleClick()
            XCTAssertTrue(url.waitForExistence(timeout: 5))
            XCTAssertEqual(url.value as? String, "https://linear.app/team/issue/ABC-12/fix")
            XCTAssertEqual(sourceTitle.value as? String, "Original issue")
            app.buttons["task-remove-source"].click()
            app.buttons["Save"].click()
            XCTAssertTrue(url.waitForNonExistence(timeout: 5))
            app.typeKey("g", modifierFlags: [])
            app.typeKey("s", modifierFlags: [])
            XCTAssertTrue(app.staticTexts["This task has no source link"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.sheets.firstMatch.exists)
            app.typeKey("z", modifierFlags: [])
            app.typeKey("g", modifierFlags: [])
            app.typeKey("s", modifierFlags: [])
            XCTAssertTrue(app.staticTexts["Opened source: https://linear.app/team/issue/ABC-12/fix"].waitForExistence(timeout: 5))
            app.typeKey("k", modifierFlags: .command)
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Open task source")
            XCTAssertTrue(app.staticTexts["Open task source"].exists)
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Review https://github.com/owner/repo/pull/456")
            app.buttons["quick-add-remove-source"].click()
            input.click()
            app.typeKey(.rightArrow, modifierFlags: .command)
            input.typeText(" 45m")
            XCTAssertEqual(input.value as? String, "Review https://github.com/owner/repo/pull/456 45m")
            XCTAssertFalse(app.buttons["quick-add-remove-source"].exists)
            app.typeKey(.return, modifierFlags: [])
            let removed = app.staticTexts["Review"].firstMatch
            XCTAssertTrue(removed.waitForExistence(timeout: 5))
            removed.doubleClick()
            XCTAssertTrue(url.waitForExistence(timeout: 5))
            XCTAssertEqual(url.value as? String, "")
            app.terminate()
        }
    }

    @MainActor
    func testEventResourcesInBothAppearances() throws {
        continueAfterFailure = false
        let resourceURLs = [
            "https://docs.google.com/document/d/demo-scheduler/edit",
            "https://docs.google.com/spreadsheets/d/demo-capacity/edit",
            "https://docs.google.com/presentation/d/demo-review/edit",
            "https://www.notion.so/demo/decisions",
            "https://www.figma.com/design/demo/calendar",
            "https://github.com/example/florida/pull/42",
            "https://linear.app/demo/issue/DEMO-21",
            "https://notes.example.com/design-review",
            "https://zoom.us/j/123456789",
            "https://meet.google.com/alt-room-xyz",
            "https://wiki.example.com/scheduler",
        ]
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance, "-uiRecordResourceOpens", "YES"]
            app.launch()
            defer { app.terminate() }
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 10))

            app.typeKey("/", modifierFlags: [])
            let input = app.textFields.firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Design review: scheduler v2")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            app.typeKey(.return, modifierFlags: [])
            let edit = app.buttons["Edit…"]
            XCTAssertTrue(edit.waitForExistence(timeout: 5))
            let document = app.buttons["event-resource-https://docs.google.com/document/d/demo-scheduler/edit"]
            XCTAssertTrue(document.waitForExistence(timeout: 5))
            XCTAssertEqual(document.label, "Scheduler v2 RFC, Google Docs")
            XCTAssertTrue(app.buttons["Resources"].exists)
            XCTAssertFalse(app.buttons["event-resource-https://meet.google.com/abc-defg-hij"].exists)
            capture(app.popovers.firstMatch, "event-resources-\(appearance)")
            document.click()
            XCTAssertTrue(edit.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Opened resource: https://docs.google.com/document/d/demo-scheduler/edit"].exists)

            app.typeKey("f", modifierFlags: [])
            let label = app.staticTexts["event-jump-demo-event-offsite"]
            XCTAssertTrue(label.waitForExistence(timeout: 5))
            let keys = try XCTUnwrap(label.value as? String).lowercased()
            XCTAssertFalse(keys.isEmpty)
            for key in keys { app.typeKey(String(key), modifierFlags: []) }
            XCTAssertTrue(document.waitForExistence(timeout: 5))
            let resourceKeys = try XCTUnwrap(document.value as? String)
            XCTAssertFalse(resourceKeys.isEmpty)
            XCTAssertTrue(resourceKeys.allSatisfy(\.isNumber))
            for key in resourceKeys { app.typeKey(String(key), modifierFlags: []) }
            XCTAssertTrue(edit.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Opened resource: https://docs.google.com/document/d/demo-scheduler/edit"].exists)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(document.waitForExistence(timeout: 5))
            let shelf = app.scrollViews["event-resource-shelf"]
            let runbook = app.buttons["event-resource-https://wiki.example.com/scheduler"]
            let unexpectedTiles = shelf.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND NOT (identifier IN %@)",
                argumentArray: ["event-resource-", resourceURLs.map { "event-resource-\($0)" }]))
            XCTAssertEqual(unexpectedTiles.count, 0)
            var shortcuts = Set<String>()
            for url in resourceURLs {
                let tile = shelf.buttons["event-resource-\(url)"]
                for _ in 0..<4 where !tile.isHittable {
                    shelf.scroll(byDeltaX: 0, deltaY: -80)
                    XCTAssertEqual(unexpectedTiles.count, 0)
                }
                XCTAssertTrue(tile.waitForExistence(timeout: 5), url)
                XCTAssertTrue(tile.isHittable, url)
                let shortcut = try XCTUnwrap(tile.value as? String, url)
                XCTAssertFalse(shortcut.isEmpty, url)
                XCTAssertTrue(shortcut.allSatisfy(\.isNumber), url)
                XCTAssertTrue(shortcuts.insert(shortcut).inserted, url)
                XCTAssertEqual(unexpectedTiles.count, 0)
            }
            XCTAssertTrue(runbook.isHittable)
            XCTAssertEqual(shortcuts.count, 11)
            for key in shortcuts {
                XCTAssertFalse(shortcuts.contains { $0 != key && $0.hasPrefix(key) })
            }
            let runbookKeys = try XCTUnwrap(runbook.value as? String)
            XCTAssertEqual(runbookKeys.count, 2)
            capture(app.popovers.firstMatch, "event-resource-two-digit-\(appearance)")
            for key in runbookKeys { app.typeKey(String(key), modifierFlags: []) }
            XCTAssertTrue(edit.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Opened resource: https://wiki.example.com/scheduler"].exists)
            XCTAssertEqual((app.radioButtons["3 Days"].value as? NSNumber)?.intValue, 1)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(document.waitForExistence(timeout: 5))
            app.typeKey("g", modifierFlags: [])
            app.typeKey("r", modifierFlags: [])
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            XCTAssertTrue(edit.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Capacity model"].exists)
            XCTAssertTrue(app.staticTexts["Scheduler follow-up"].exists)
            capture(window, "event-resource-picker-\(appearance)")
            app.typeKey(.downArrow, modifierFlags: [])
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Opened resource: https://docs.google.com/spreadsheets/d/demo-capacity/edit"].exists)

            app.typeKey("k", modifierFlags: .command)
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Open event resources")
            XCTAssertTrue(app.staticTexts["Open event resources"].exists)
            app.typeKey(.return, modifierFlags: [])
            let resources = app.textFields["Open an event resource…"]
            XCTAssertTrue(resources.waitForExistence(timeout: 5))
            resources.typeText("Scheduler follow-up")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(resources.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Opened resource: https://linear.app/demo/issue/DEMO-21"].exists)

            app.typeKey("/", modifierFlags: [])
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Lunch with Priya")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(edit.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Resources"].exists)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(edit.waitForNonExistence(timeout: 5))
            app.typeKey("g", modifierFlags: [])
            app.typeKey("r", modifierFlags: [])
            XCTAssertTrue(app.staticTexts["This event has no resources"].exists)
        }
    }

    @MainActor
    func testHiddenProtectedDayAndStoredReason() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance, "-uiRecordResourceOpens", "YES"]
            app.launch()
            let indicator = app.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "day-blocking-", "-demo-event-holiday")).firstMatch
            XCTAssertTrue(indicator.waitForExistence(timeout: 15))
            XCTAssertTrue(indicator.label.contains("Public holiday"))
            XCTAssertEqual(indicator.value as? String, "Automatic: US public holiday on your calendar.")
            capture(app, "protected-hidden-day-header-mac-\(appearance)")
            indicator.click()
            let choice = app.descendants(matching: .any).matching(identifier: "event-blocks-day-demo-event-holiday").firstMatch
            let reason = app.descendants(matching: .any)
                .matching(identifier: "event-blocking-reason-demo-event-holiday").firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            XCTAssertEqual(choice.value as? String, "Automatic")
            XCTAssertTrue((reason.value as? String ?? "").contains("Automatic: US public holiday"))
            choice.descendants(matching: .any)["Does not block"].click()
            XCTAssertTrue(reason.waitForExistence(timeout: 5))
            XCTAssertTrue((reason.value as? String ?? "").contains("Manual override: Does not block"))
            XCTAssertTrue((reason.value as? String ?? "").contains("Automatic: US public holiday"))
            capture(app, "protected-day-manual-reason-mac-\(appearance)")
            choice.descendants(matching: .any)["Automatic"].click()
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(indicator.waitForExistence(timeout: 5))
            app.typeKey("f", modifierFlags: [])
            XCTAssertFalse(app.staticTexts["event-jump-demo-event-holiday"].exists)
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey("m", modifierFlags: .shift)
            XCTAssertTrue(indicator.waitForExistence(timeout: 5))
            XCTAssertTrue(indicator.isHittable)
            capture(app, "protected-hidden-day-month-mac-\(appearance)")
            indicator.click()
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            XCTAssertTrue((reason.value as? String ?? "").contains("Automatic: US public holiday"))
            choice.descendants(matching: .any)["Does not block"].click()
            XCTAssertTrue(reason.waitForExistence(timeout: 5))
            XCTAssertTrue((reason.value as? String ?? "").contains("Manual override: Does not block"))
            XCTAssertTrue((reason.value as? String ?? "").contains("Automatic: US public holiday"))
            choice.descendants(matching: .any)["Automatic"].click()
            XCTAssertTrue(indicator.waitForExistence(timeout: 5))
            XCTAssertTrue((reason.value as? String ?? "").contains("Automatic: US public holiday"))
            let resource = app.buttons["event-resource-https://example.com/holiday-details"]
            XCTAssertTrue(resource.waitForExistence(timeout: 5))
            XCTAssertEqual(resource.value as? String, "1")
            app.typeKey("1", modifierFlags: [])
            XCTAssertTrue(choice.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Opened resource: https://example.com/holiday-details"].exists)
            indicator.click()
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            app.typeKey("g", modifierFlags: [])
            app.typeKey("r", modifierFlags: [])
            let resourceInput = app.textFields["Open an event resource…"]
            XCTAssertTrue(resourceInput.waitForExistence(timeout: 5))
            resourceInput.typeText("example")
            XCTAssertTrue(app.descendants(matching: .any)["event-resource-result-https://example.com/holiday-details"].firstMatch.exists)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(resourceInput.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Opened resource: https://example.com/holiday-details"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testEventDayBlockingOverrides() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
            app.typeKey(",", modifierFlags: .command)
            let calendars = app.toolbars.buttons["Calendars"]
            XCTAssertTrue(calendars.waitForExistence(timeout: 5))
            calendars.click()
            let showBirthdays = app.checkBoxes["calendar-selected-demo-cal-birthdays"]
            XCTAssertTrue(showBirthdays.waitForExistence(timeout: 5))
            XCTAssertTrue(showBirthdays.isEnabled)
            XCTAssertEqual((showBirthdays.value as? NSNumber)?.boolValue, false)
            showBirthdays.click()
            app.typeKey("w", modifierFlags: .command)

            app.typeKey("k", modifierFlags: .command)
            let palette = app.textFields.firstMatch
            XCTAssertTrue(palette.waitForExistence(timeout: 5))
            palette.typeText("Cycle day blocking")
            XCTAssertTrue(app.staticTexts["Cycle day blocking"].exists)
            app.typeKey(.escape, modifierFlags: [])

            app.typeKey("f", modifierFlags: [])
            let birthday = app.staticTexts["event-jump-demo-event-birthday"]
            XCTAssertTrue(birthday.waitForExistence(timeout: 5))
            let keys = try XCTUnwrap(birthday.value as? String).lowercased()
            for key in keys { app.typeKey(String(key), modifierFlags: []) }
            let choice = app.descendants(matching: .any).matching(identifier: "event-blocks-day-demo-event-birthday").firstMatch
            let effective = app.staticTexts["event-blocks-day-effective-demo-event-birthday"]
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            XCTAssertTrue(choice.isEnabled)
            XCTAssertEqual(choice.value as? String, "Automatic")
            XCTAssertEqual(effective.value as? String, "Does not block scheduling")
            XCTAssertFalse(app.buttons["Edit…"].exists)
            for expected in ["Blocks", "Does not block", "Automatic"] {
                app.typeKey("r", modifierFlags: [])
                app.typeKey("b", modifierFlags: [])
                XCTAssertEqual(choice.value as? String, expected)
            }
            choice.descendants(matching: .any)["Blocks"].click()
            XCTAssertEqual(effective.value as? String, "Blocks your day")
            capture(app, "event-day-blocking-read-only-mac-\(appearance)")
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey(",", modifierFlags: .command)
            XCTAssertTrue(calendars.waitForExistence(timeout: 5))
            calendars.click()
            showBirthdays.click()
            XCTAssertEqual((showBirthdays.value as? NSNumber)?.boolValue, false)
            app.typeKey("w", modifierFlags: .command)
            let hiddenBirthday = app.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "day-blocking-", "-demo-event-birthday")).firstMatch
            XCTAssertTrue(hiddenBirthday.waitForExistence(timeout: 5))
            hiddenBirthday.click()
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            XCTAssertEqual(choice.value as? String, "Blocks")
            choice.descendants(matching: .any)["Does not block"].click()
            XCTAssertEqual(choice.value as? String, "Does not block")
            XCTAssertEqual(effective.value as? String, "Does not block scheduling")
            choice.descendants(matching: .any)["Automatic"].click()
            XCTAssertEqual(choice.value as? String, "Automatic")
            let birthdayReason = app.staticTexts["event-blocking-reason-demo-event-birthday"]
            XCTAssertTrue((birthdayReason.value as? String ?? "").hasPrefix("Automatic:"))
            capture(app, "hidden-informational-event-reset-mac-\(appearance)")
            choice.descendants(matching: .any)["Blocks"].click()
            XCTAssertEqual(choice.value as? String, "Blocks")
            choice.descendants(matching: .any)["Automatic"].click()
            XCTAssertEqual(choice.value as? String, "Automatic")
            app.typeKey(.escape, modifierFlags: [])

            app.typeKey("f", modifierFlags: [])
            let ooo = app.staticTexts["event-jump-demo-event-ooo"]
            XCTAssertTrue(ooo.waitForExistence(timeout: 5))
            let oooKeys = try XCTUnwrap(ooo.value as? String).lowercased()
            for key in oooKeys { app.typeKey(String(key), modifierFlags: []) }
            let oooChoice = app.descendants(matching: .any).matching(identifier: "event-blocks-day-demo-event-ooo").firstMatch
            let oooEffective = app.staticTexts["event-blocks-day-effective-demo-event-ooo"]
            XCTAssertTrue(oooChoice.waitForExistence(timeout: 5))
            XCTAssertEqual(oooChoice.value as? String, "Automatic")
            XCTAssertEqual(oooEffective.value as? String, "Does not block scheduling")
            XCTAssertTrue((app.staticTexts["event-blocking-reason-demo-event-ooo"].value as? String ?? "").contains("A teammate is out of office"))
            oooChoice.descendants(matching: .any)["Blocks"].click()
            XCTAssertEqual(oooEffective.value as? String, "Blocks your day")
            oooChoice.descendants(matching: .any)["Does not block"].click()
            XCTAssertEqual(oooEffective.value as? String, "Does not block scheduling")
            capture(app, "event-day-blocking-ooo-override-mac-\(appearance)")
            oooChoice.descendants(matching: .any)["Automatic"].click()
            XCTAssertEqual(oooEffective.value as? String, "Does not block scheduling")
            app.terminate()
        }
    }

    @MainActor
    func testCalendarVisibilityAndBlockingAreIndependent() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
            app.typeKey(",", modifierFlags: .command)
            let calendars = app.toolbars.buttons["Calendars"]
            XCTAssertTrue(calendars.waitForExistence(timeout: 5))
            calendars.click()
            let visible = app.checkBoxes["calendar-selected-demo-cal-ooo"]
            let blocking = app.checkBoxes["calendar-blocks-scheduling-demo-cal-ooo"]
            let account = app.staticTexts["calendar-account-header-demo-personal"]
            let firstCalendar = app.staticTexts["calendar-name-demo-family"]
            XCTAssertTrue(firstCalendar.waitForExistence(timeout: 5))
            XCTAssertTrue(account.isHittable)
            XCTAssertTrue(firstCalendar.isHittable)
            let gap = firstCalendar.frame.minY - account.frame.maxY
            XCTAssertGreaterThanOrEqual(gap, 0)
            XCTAssertLessThanOrEqual(gap, 40, "The first account must not reserve an empty section-header band")
            capture(app.windows.firstMatch, "calendar-account-spacing-mac-\(appearance)")
            for _ in 0..<8 where !(blocking.exists && blocking.isHittable) {
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
                    .scroll(byDeltaX: 0, deltaY: -180)
            }
            XCTAssertTrue(visible.isHittable)
            XCTAssertTrue(blocking.isHittable)
            XCTAssertEqual((visible.value as? NSNumber)?.boolValue, true)
            XCTAssertEqual((blocking.value as? NSNumber)?.boolValue, true)

            blocking.click()
            XCTAssertEqual((blocking.value as? NSNumber)?.boolValue, false)
            XCTAssertEqual((visible.value as? NSNumber)?.boolValue, true)
            visible.click()
            XCTAssertEqual((visible.value as? NSNumber)?.boolValue, false)
            XCTAssertEqual((blocking.value as? NSNumber)?.boolValue, false)
            blocking.click()
            XCTAssertEqual((blocking.value as? NSNumber)?.boolValue, true)
            XCTAssertEqual((visible.value as? NSNumber)?.boolValue, false)
            capture(app.windows.firstMatch, "calendar-hidden-blocking-mac-\(appearance)")

            blocking.click()
            XCTAssertEqual((blocking.value as? NSNumber)?.boolValue, false)
            XCTAssertEqual((visible.value as? NSNumber)?.boolValue, false)
            visible.click()
            XCTAssertEqual((visible.value as? NSNumber)?.boolValue, true)
            XCTAssertEqual((blocking.value as? NSNumber)?.boolValue, false)
            capture(app.windows.firstMatch, "calendar-visible-informational-mac-\(appearance)")
            app.terminate()
        }
    }

    @MainActor
    func testCompletionStamp() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            let row = app.staticTexts["Renew VPN certificate"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            row.doubleClick()
            XCTAssertTrue(app.sheets.buttons["Mark done"].waitForExistence(timeout: 5))
            app.sheets.buttons["Mark done"].click()
            XCTAssertTrue(row.waitForNonExistence(timeout: 5))
            // Center on now, where the stamp is. `z` is undo.
            app.typeKey("g", modifierFlags: [])
            app.typeKey("n", modifierFlags: [])
            let stamp = app.staticTexts["Completed: Renew VPN certificate"]
            XCTAssertTrue(stamp.waitForExistence(timeout: 5))
            XCTAssertTrue((stamp.value as? String)?.hasPrefix("Done at ") == true)
            capture(app.windows.firstMatch, "completed-at-now-mac-\(appearance)")
            app.typeKey("m", modifierFlags: .shift)
            capture(app.windows.firstMatch, "completed-month-mac-\(appearance)")
            app.typeKey("d", modifierFlags: [])
            app.typeKey("u", modifierFlags: [])
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(stamp.waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func testRecurringEventCreation() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
            app.typeKey("c", modifierFlags: .shift)
            let details = app.buttons["event-quick-add-details"]
            XCTAssertTrue(details.waitForExistence(timeout: 5))
            details.click()
            let title = app.sheets.textFields.firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            title.typeText("Weekly planning")
            let calendar = app.buttons["event-calendar"]
            XCTAssertEqual(calendar.value as? String, "demo@sempre-health.com")
            calendar.click()
            let calendarSearch = app.textFields["event-calendar-search"]
            XCTAssertTrue(calendarSearch.waitForExistence(timeout: 5))
            let choices = ["demo@sempre-health.com", "demo@personal.example", "A&S Family Calendar", "teammate@sempre-health.com"]
                .enumerated().map { index, name in
                    let choice = app.buttons["event-calendar-option-\(index)"]
                    XCTAssertTrue(choice.waitForExistence(timeout: 5))
                    XCTAssertTrue(choice.label.contains(name))
                    return choice
                }
            XCTAssertTrue(choices.allSatisfy(\.exists))
            let tops = choices.map(\.frame.minY)
            XCTAssertEqual(tops, tops.sorted())
            capture(app.windows.firstMatch, "calendar-order-\(appearance)")
            choices[0].click()
            XCTAssertTrue(calendarSearch.waitForNonExistence(timeout: 5))
            calendar.click()
            XCTAssertTrue(calendarSearch.waitForExistence(timeout: 5))
            app.typeText("personal")
            waitForValue("personal", of: calendarSearch)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(calendarSearch.waitForNonExistence(timeout: 5))
            XCTAssertEqual(calendar.value as? String, "demo@sempre-health.com")
            XCTAssertEqual(title.value as? String, "Weekly planning")
            let startTime = app.buttons["time-Starts"]
            XCTAssertTrue(startTime.exists)
            startTime.click()
            let timeSearch = app.textFields["time-Starts-search"]
            XCTAssertTrue(timeSearch.waitForExistence(timeout: 5))
            let at = Calendar.current.date(bySettingHour: 10, minute: 15, second: 0, of: Date())!
            let timeLabel = at.formatted(.dateTime.hour().minute())
            let timeOptions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'time-Starts-option-'"))
            app.typeText(at.addingTimeInterval(60).formatted(.dateTime.hour().minute()))
            XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 5))
            XCTAssertEqual(timeOptions.count, 0)
            app.typeKey("a", modifierFlags: .command)
            let followingTime = at.addingTimeInterval(900).formatted(.dateTime.hour().minute())
            app.typeText(followingTime)
            XCTAssertTrue(timeOptions.firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(timeOptions.firstMatch.label.contains(followingTime))
            app.typeKey("a", modifierFlags: .command)
            app.typeText(timeLabel)
            waitForValue(timeLabel, of: timeSearch)
            XCTAssertTrue(timeOptions.firstMatch.waitForExistence(timeout: 5))
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(timeSearch.waitForNonExistence(timeout: 5))
            XCTAssertEqual(startTime.value as? String, timeLabel)
            let repeatPicker = app.buttons["event-repeat"]
            XCTAssertTrue(repeatPicker.exists)
            app.buttons["Cancel"].hover()
            title.hover()
            repeatPicker.hover()
            repeatPicker.click()
            let repeatSearch = app.textFields["event-repeat-search"]
            XCTAssertTrue(repeatSearch.waitForExistence(timeout: 5))
            app.typeText("Weekly")
            waitForValue("Weekly", of: repeatSearch)
            XCTAssertTrue(app.buttons["event-repeat-option-2"].waitForExistence(timeout: 5))
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(repeatSearch.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Every 1 week"].waitForExistence(timeout: 5))
            app.switches["event-repeat-limit"].click()
            XCTAssertTrue(app.staticTexts["Ends after 10 occurrences"].exists)
            XCTAssertEqual((app.switches["event-repeat-limit"].value as? NSNumber)?.boolValue, true)
            app.buttons["Add Event"].hover()
            capture(app.windows.firstMatch, "event-recurring-\(appearance)")
            app.buttons["Add Event"].click()
            XCTAssertTrue(repeatPicker.waitForNonExistence(timeout: 5))
            app.typeKey("e", modifierFlags: .shift)
            let saved = app.textFields.matching(NSPredicate(format: "value == %@", "Weekly planning")).firstMatch
            XCTAssertTrue(saved.waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func testNaturalLanguageEventCapture() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
            app.typeKey("c", modifierFlags: .shift)
            let input = app.textFields["event-quick-add-input"]
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("lunch with Dana tomorrow 12-1 at Blue Bottle")
            XCTAssertTrue(app.buttons["event-quick-add-title"].exists)
            XCTAssertTrue(app.buttons["event-quick-add-date"].exists)
            XCTAssertTrue(app.buttons["event-quick-add-time"].exists)
            XCTAssertTrue(app.buttons["event-quick-add-location"].exists)
            let destination = app.descendants(matching: .any).matching(identifier: "event-quick-add-destination").firstMatch
            XCTAssertTrue(destination.waitForExistence(timeout: 5))
            XCTAssertTrue(destination.label.contains("demo@sempre-health.com"), destination.debugDescription)
            capture(app.windows.firstMatch, "event-preview-\(appearance)")

            app.typeKey("6", modifierFlags: .command)
            let title = app.textFields["event-quick-add-edit-title"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            app.typeKey("a", modifierFlags: .command)
            title.typeText("Lunch with Dana and Lee")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(title.waitForNonExistence(timeout: 5))
            XCTAssertTrue(input.exists)
            app.typeKey("3", modifierFlags: .command)
            let personal = app.buttons["event-quick-add-calendar-demo-cal-personal"]
            XCTAssertTrue(personal.waitForExistence(timeout: 5))
            personal.click()
            XCTAssertTrue(personal.waitForNonExistence(timeout: 5))
            XCTAssertTrue(destination.label.contains("demo@personal.example"), destination.debugDescription)
            capture(app.windows.firstMatch, "event-corrected-\(appearance)")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))

            app.typeKey("e", modifierFlags: .shift)
            let savedTitle = app.textFields["event-editor-title"]
            XCTAssertTrue(savedTitle.waitForExistence(timeout: 5))
            XCTAssertEqual(savedTitle.value as? String, "Lunch with Dana and Lee")
            XCTAssertEqual(app.buttons["event-calendar"].value as? String, "demo@personal.example")
            XCTAssertEqual(app.staticTexts["event-editor-account"].value as? String, "demo@personal.example")
            XCTAssertFalse(app.buttons["event-calendar"].isEnabled)
            XCTAssertEqual(app.textFields["event-editor-location"].value as? String, "Blue Bottle")
            XCTAssertEqual((app.switches["event-editor-all-day"].value as? NSNumber)?.intValue, 0)
            XCTAssertEqual(app.buttons["time-Starts"].value as? String, eventTimeLabel(hour: 12))
            XCTAssertEqual(app.buttons["time-Ends"].value as? String, eventTimeLabel(hour: 13))
            XCTAssertFalse(input.exists)
            capture(app.windows.firstMatch, "event-saved-\(appearance)")
            app.terminate()
        }
    }

    @MainActor
    func testEventComposerFullFormPrefill() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
        app.typeKey("k", modifierFlags: .command)
        let palette = app.textFields.firstMatch
        XCTAssertTrue(palette.waitForExistence(timeout: 5))
        palette.typeText("New event")
        app.typeKey(.return, modifierFlags: [])
        let input = app.textFields["event-quick-add-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("Planning every tuesday 10am 45m at Blue Bottle")
        app.typeKey("e", modifierFlags: .command)
        let title = app.textFields["event-editor-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertFalse(input.exists)
        XCTAssertEqual(app.sheets.count, 1)
        XCTAssertEqual(title.value as? String, "Planning")
        XCTAssertEqual(app.textFields["event-editor-location"].value as? String, "Blue Bottle")
        XCTAssertEqual(app.buttons["time-Starts"].value as? String, eventTimeLabel(hour: 10))
        XCTAssertEqual(app.buttons["time-Ends"].value as? String, eventTimeLabel(hour: 10, minute: 45))
        XCTAssertEqual(app.buttons["event-repeat"].value as? String, "Weekly")
        XCTAssertTrue(app.staticTexts["Every 1 week"].exists)
        XCTAssertEqual(app.buttons["event-calendar"].value as? String, "demo@sempre-health.com")
        XCTAssertEqual(app.staticTexts["event-editor-account"].value as? String, "demo@sempre-health.com")
        capture(app.windows.firstMatch, "event-full-form-prefilled")
        app.sheets.buttons["Add Event"].click()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        app.typeKey("e", modifierFlags: .shift)
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Planning")
    }

    @MainActor
    func testEventComposerMenuAndGridEntries() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuBarItems["File"].menus.menuItems["New Event…"].click()
        let input = app.textFields["event-quick-add-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("Team retreat tomorrow all day")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(input.waitForNonExistence(timeout: 5))
        app.typeKey("e", modifierFlags: .shift)
        let title = app.textFields["event-editor-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Team retreat")
        XCTAssertEqual((app.switches["event-editor-all-day"].value as? NSNumber)?.intValue, 1)
        XCTAssertFalse(app.buttons["time-Starts"].exists)
        XCTAssertFalse(app.buttons["time-Ends"].exists)
        app.sheets.buttons["Cancel"].click()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
        let grid = app.descendants(matching: .any).matching(identifier: "calendar-time-grid").firstMatch
        XCTAssertTrue(grid.exists)
        let slot = grid.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 100, dy: 465))
        XCTAssertTrue(app.windows.firstMatch.frame.contains(slot.screenPoint))
        slot.hover()
        slot.rightClick()
        let createEvent = app.windows.firstMatch.menuItems["New Event…"]
        XCTAssertTrue(createEvent.waitForExistence(timeout: 5))
        createEvent.click()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        app.typeKey("e", modifierFlags: .command)
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["time-Starts"].value as? String, eventTimeLabel(hour: 7, minute: 45))
        XCTAssertEqual(app.buttons["time-Ends"].value as? String, eventTimeLabel(hour: 8, minute: 15))
    }

    private func eventTimeLabel(hour: Int, minute: Int = 0) -> String {
        let at = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
        return at.formatted(.dateTime.hour().minute())
    }

    @MainActor
    func testSelectorUpdatesAfterRefocusingTheSameField() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
        try typeJumpLabel(of: "demo-task-vpn", in: app)
        app.buttons["task-due"].click()
        let search = app.textFields["task-due-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("invalid first")
        let preview = app.staticTexts["task-due-preview"]
        let invalid = "Try ‘tomorrow’, ‘nov 20’ or ‘next mon 3pm’"
        waitForValue(invalid, of: preview)
        app.typeKey(.tab, modifierFlags: [])
        app.typeKey(.rightArrow, modifierFlags: [])
        waitForValue("", of: search)
        search.click()
        search.typeText("invalid after refocus")
        waitForValue("invalid after refocus", of: search)
        waitForValue(invalid, of: preview)
    }

    @MainActor
    func testSmartAddSuggestionsInBothAppearances() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 10))
            app.typeKey("c", modifierFlags: [])
            let input = app.textFields["palette-input"]
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Review #")
            let engineering = app.buttons["smart-add-suggestion-#demo-eng"]
            let infosec = app.buttons["smart-add-suggestion-#demo-infosec"]
            XCTAssertTrue(engineering.waitForExistence(timeout: 5))
            let visibleChoices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "smart-add-suggestion-#"))
                .allElementsBoundByIndex.filter {
                    $0.isHittable && $0.frame.minY >= input.frame.maxY
                        && $0.frame.maxY <= window.frame.maxY
                }
            XCTAssertGreaterThanOrEqual(visibleChoices.count, 4)
            capture(window, "smart-add-four-category-rows-\(appearance)")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(engineering.waitForNonExistence(timeout: 5))
            XCTAssertTrue(input.exists)
            input.typeText("wo")
            XCTAssertTrue(engineering.waitForExistence(timeout: 5))
            XCTAssertTrue(infosec.exists)
            XCTAssertFalse(app.buttons["smart-add-suggestion-#demo-home"].exists)
            app.typeKey(.downArrow, modifierFlags: [])
            waitForValue("Highlighted", of: infosec)
            app.typeKey(.upArrow, modifierFlags: [])
            waitForValue("Highlighted", of: engineering)
            app.typeKey(.downArrow, modifierFlags: [])
            app.typeKey(.tab, modifierFlags: [])
            waitForValue("Review #Work-Infosec ", of: input)
            XCTAssertTrue(engineering.waitForNonExistence(timeout: 5))
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))

            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Keep #wo tail")
            XCTAssertFalse(engineering.exists)
            app.typeKey(.leftArrow, modifierFlags: .command)
            for _ in 0..<8 { app.typeKey(.rightArrow, modifierFlags: []) }
            XCTAssertTrue(engineering.waitForExistence(timeout: 5))
            app.typeKey(.leftArrow, modifierFlags: .shift)
            XCTAssertTrue(engineering.waitForNonExistence(timeout: 5))
            app.typeKey(.rightArrow, modifierFlags: .shift)
            XCTAssertTrue(engineering.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(engineering.frame.minX, input.frame.minX + 20)
            XCTAssertLessThan(engineering.frame.minY, input.frame.maxY + 20)
            capture(window, "smart-add-suggestions-\(appearance)")
            app.typeKey(.tab, modifierFlags: [])
            waitForValue("Keep #Work-Engineering tail", of: input)
            input.typeText("new ")
            waitForValue("Keep #Work-Engineering new tail", of: input)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))

            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Keep ^tomorrow tail")
            app.typeKey(.leftArrow, modifierFlags: .command)
            for _ in 0..<14 { app.typeKey(.rightArrow, modifierFlags: []) }
            XCTAssertTrue(app.buttons["smart-add-suggestion-^tomorrow"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["smart-add-suggestion-^today"].exists)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.exists)
            input.typeText("new ")
            waitForValue("Keep ^tomorrow new tail", of: input)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))

            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Smart recurring review #work-inf")
            XCTAssertTrue(infosec.waitForExistence(timeout: 5))
            app.typeKey(.tab, modifierFlags: [])
            input.typeText("^tom")
            XCTAssertTrue(app.buttons["smart-add-suggestion-^tomorrow"].waitForExistence(timeout: 5))
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.exists)
            input.typeText("!hi")
            XCTAssertTrue(app.buttons["smart-add-suggestion-!2"].waitForExistence(timeout: 5))
            app.typeKey(.tab, modifierFlags: [])
            input.typeText("@err")
            XCTAssertTrue(app.buttons["smart-add-suggestion-@errand"].waitForExistence(timeout: 5))
            app.typeKey(.tab, modifierFlags: [])
            input.typeText("*week")
            XCTAssertTrue(app.buttons["smart-add-suggestion-*weekly"].waitForExistence(timeout: 5))
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(app.descendants(matching: .any)["smart-add-preview-recurrence"].waitForExistence(timeout: 5))
            input.typeText("=45m ~today // Bring report")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            openTaskRow("Smart recurring review", in: app)
            XCTAssertTrue(app.buttons["task-category"].waitForExistence(timeout: 5))
            waitForValue("Work Infosec", of: app.buttons["task-category"])
            waitForValue("High", of: app.buttons["task-priority"])
            waitForValue("Errand", of: app.buttons["task-context"])
            waitForValue("45", of: app.textFields["task-duration"])
            waitForValue("Bring report", of: app.descendants(matching: .any)["task-notes"])
            let repeatField = app.buttons["task-repeat"]
            for _ in 0..<6 where !repeatField.exists {
                app.sheets.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -180)
            }
            XCTAssertTrue(repeatField.waitForExistence(timeout: 5))
            waitForValue("Weekly", of: repeatField)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(app.buttons["task-category"].waitForNonExistence(timeout: 5))

            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Smart no deadline ^no")
            XCTAssertTrue(app.buttons["smart-add-suggestion-^none"].waitForExistence(timeout: 5))
            app.typeKey(.tab, modifierFlags: [])
            let noDuePreview = app.descendants(matching: .any)["smart-add-preview-due"]
            XCTAssertTrue(noDuePreview.waitForExistence(timeout: 5))
            XCTAssertEqual(noDuePreview.value as? String, "Someday")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            openTaskRow("Smart no deadline", in: app)
            XCTAssertTrue(app.buttons["task-due"].waitForExistence(timeout: 5))
            waitForValue("No date", of: app.buttons["task-due"])
            app.typeKey(.escape, modifierFlags: [])
        }
    }

    @MainActor
    func testSmartAddAIHandoffKeepsLocalFields() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
        app.typeKey("c", modifierFlags: [])
        let input = app.textFields["palette-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("AI review #home ^none ")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(app.textFields["task-title"].waitForExistence(timeout: 5))
        waitForValue("AI review", of: app.textFields["task-title"])
        waitForValue("Home", of: app.buttons["task-category"])
        waitForValue("No date", of: app.buttons["task-due"])
        XCTAssertEqual((app.checkBoxes["task-someday"].value as? NSNumber)?.intValue, 1)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.textFields["task-title"].waitForNonExistence(timeout: 5))
        app.typeKey("c", modifierFlags: [])
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("AI recurring review #home *weekly ")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(app.textFields["task-title"].waitForExistence(timeout: 5))
        waitForValue("AI recurring review", of: app.textFields["task-title"])
        let repeatField = app.buttons["task-repeat"]
        for _ in 0..<6 where !repeatField.exists {
            app.sheets.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -180)
        }
        XCTAssertTrue(repeatField.waitForExistence(timeout: 5))
        waitForValue("Weekly", of: repeatField)
    }

    @MainActor
    func testCalendarAndQuickAddInBothAppearances() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 10))
            app.buttons["Today"].hover()
            capture(window, "calendar-\(appearance)")

            app.typeKey("k", modifierFlags: .command)
            let input = app.textFields.firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.hover()
            input.typeText("Next day")
            XCTAssertEqual(input.value as? String, ">Next day")
            XCTAssertTrue(app.staticTexts["Next day"].exists)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))

            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Write launch notes 30m")
            XCTAssertTrue(app.staticTexts["Write launch notes"].exists)
            capture(window, "quick-add-\(appearance)")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Write launch notes"].waitForExistence(timeout: 5))

            // Capture month mode after the text field resigns focus.
            app.typeKey("m", modifierFlags: .shift)
            XCTAssertEqual((app.radioButtons["Month"].value as? NSNumber)?.intValue, 1)
            capture(window, "month-\(appearance)")
        }
    }

    /// Projects, the brief and the task editor, new and on an open task, each opened by its keys.
    @MainActor
    func testPlanScreensInBothAppearances() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["open-projects"].exists)
            XCTAssertTrue(app.buttons["open-brief"].exists)

            // The hour three projects share is after lunch: day view, scrolled to the afternoon.
            app.typeKey("d", modifierFlags: [])
            XCTAssertEqual((app.radioButtons["Day"].value as? NSNumber)?.intValue, 1)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.7)).scroll(byDeltaX: 0, deltaY: -260)
            capture(window, "lanes-\(appearance)")

            app.typeKey("g", modifierFlags: [])
            app.typeKey("p", modifierFlags: [])
            // A project with no tasks: only the Projects sheet can show it.
            XCTAssertTrue(app.staticTexts["Home network rebuild"].waitForExistence(timeout: 5))
            capture(window, "projects-\(appearance)")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(app.staticTexts["Home network rebuild"].waitForNonExistence(timeout: 5))

            app.typeKey("g", modifierFlags: [])
            app.typeKey("b", modifierFlags: [])
            let headline = app.staticTexts["Keys first, then a three-project hour after lunch"]
            XCTAssertTrue(headline.waitForExistence(timeout: 5))
            capture(window, "brief-\(appearance)")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(headline.waitForNonExistence(timeout: 5))

            app.typeKey("n", modifierFlags: .shift)
            XCTAssertTrue(app.buttons["task-project"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["task-attention"].exists)
            capture(window, "task-editor-\(appearance)")
            // A new task opens unfocused, so the first Escape cancels.
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(app.buttons["task-project"].waitForNonExistence(timeout: 5))

            // An open task: Mark done on top, then both dates. This one was due yesterday, so
            // a start of today moves its due date to tomorrow. One click opens the row.
            let row = app.staticTexts["Renew VPN certificate"].firstMatch
            let priority = app.buttons["task-priority"]
            row.click()
            XCTAssertTrue(priority.waitForExistence(timeout: 5))
            app.buttons["task-start"].click()
            let startSearch = app.textFields["task-start-search"]
            XCTAssertTrue(startSearch.waitForExistence(timeout: 5))
            app.typeText("today")
            waitForValue("today", of: startSearch)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(startSearch.waitForNonExistence(timeout: 5))
            let today = Calendar.current.startOfDay(for: Date())
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!
            XCTAssertEqual(app.buttons["task-start"].value as? String,
                           today.formatted(.dateTime.month(.abbreviated).day().year()))
            XCTAssertTrue((app.buttons["task-due"].value as? String)?.hasPrefix(
                tomorrow.formatted(.dateTime.month(.abbreviated).day().year())) == true)
            capture(window, "task-editor-open-\(appearance)")
            app.typeKey(.escape, modifierFlags: [])
        }
    }

    /// The keys on an opened item. `f` and a label open a task with the keyboard in no field, so
    /// each control's key acts: `p` searches priorities, `s` chooses a start date or clears it,
    /// Space marks the task done, and `z` on the calendar brings it back. An event's popover
    /// shows its keys the same way.
    @MainActor
    func testKeysOnAnOpenedItemInBothAppearances() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 10))

            try typeJumpLabel(of: "demo-task-vpn", in: app)
            let priority = app.buttons["task-priority"]
            XCTAssertTrue(priority.waitForExistence(timeout: 5), "the label should open the task")
            capture(window, "task-keys-\(appearance)")

            let before = try XCTUnwrap(priority.value as? String)
            XCTAssertEqual(before, "High")
            app.typeKey("p", modifierFlags: [])
            let prioritySearch = app.textFields["task-priority-search"]
            XCTAssertTrue(prioritySearch.waitForExistence(timeout: 5))
            XCTAssertEqual(priority.value as? String, before)
            app.typeText("Low")
            waitForValue("Low", of: prioritySearch)
            XCTAssertTrue(app.buttons["task-priority-option-3"].waitForExistence(timeout: 5))
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(prioritySearch.waitForNonExistence(timeout: 5))
            waitForValue("Low", of: priority)
            app.typeKey("p", modifierFlags: .shift)
            XCTAssertTrue(prioritySearch.waitForExistence(timeout: 5))
            XCTAssertEqual(priority.value as? String, "Low")
            app.typeText(before)
            waitForValue(before, of: prioritySearch)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(prioritySearch.waitForNonExistence(timeout: 5))
            waitForValue(before, of: priority)

            let start = app.buttons["task-start"]
            XCTAssertEqual(start.value as? String, "No date")
            app.typeKey("s", modifierFlags: [])
            let startSearch = app.textFields["task-start-search"]
            XCTAssertTrue(startSearch.waitForExistence(timeout: 5))
            app.typeText("today")
            waitForValue("today", of: startSearch)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(startSearch.waitForNonExistence(timeout: 5))
            let today = Calendar.current.startOfDay(for: Date())
            waitForValue(today.formatted(.dateTime.month(.abbreviated).day().year()), of: start)
            app.typeKey("s", modifierFlags: .shift)
            XCTAssertTrue(startSearch.waitForExistence(timeout: 5))
            app.typeText("none")
            waitForValue("none", of: startSearch)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(startSearch.waitForNonExistence(timeout: 5))
            waitForValue("No date", of: start)

            // Space finishes the task: the editor closes and its row leaves the pane.
            let done = app.buttons["task-done-demo-task-vpn"]
            app.typeKey(.space, modifierFlags: [])
            XCTAssertTrue(priority.waitForNonExistence(timeout: 5))
            XCTAssertTrue(done.waitForNonExistence(timeout: 5))
            app.typeKey("z", modifierFlags: [])
            XCTAssertTrue(done.waitForExistence(timeout: 5), "z should undo Mark done")

            // The grid is a canvas, so search finds the event; Return then opens its popover.
            app.typeKey("/", modifierFlags: [])
            let input = app.textFields.firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Standup")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(app.buttons["Edit…"].waitForExistence(timeout: 5))
            capture(window, "event-keys-\(appearance)")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(app.buttons["Edit…"].waitForNonExistence(timeout: 5))
        }
    }

    @MainActor
    func testCategorySelectorInBothAppearances() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
            try typeJumpLabel(of: "demo-task-vpn", in: app)
            let editorTitle = app.textFields.matching(NSPredicate(format: "value == %@", "Renew VPN certificate")).firstMatch
            XCTAssertTrue(editorTitle.waitForExistence(timeout: 5))
            let category = app.buttons["task-category"]
            XCTAssertEqual(category.value as? String, "Inbox")
            let search = app.textFields["task-category-search"]
            let options = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'task-category-option-'"))

            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            app.typeText("engineering")
            waitForValue("engineering", of: search)
            XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 5))
            XCTAssertEqual(options.count, 1)
            XCTAssertTrue(options.firstMatch.label.contains("Work Engineering"))
            XCTAssertEqual(category.value as? String, "Inbox")
            capture(app, "category-selector-\(appearance)")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
            waitForValue("Work Engineering", of: category)
            XCTAssertTrue(editorTitle.exists, "choosing a category must not save the editor")

            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            app.typeText("infosec")
            waitForValue("infosec", of: search)
            XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(options.firstMatch.label.contains("Work Infosec"))
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
            XCTAssertEqual(category.value as? String, "Work Engineering")
            XCTAssertTrue(editorTitle.exists)
            app.typeKey("p", modifierFlags: [])
            let prioritySearch = app.textFields["task-priority-search"]
            XCTAssertTrue(prioritySearch.waitForExistence(timeout: 5), "a field key must work immediately after cancelling a query")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(prioritySearch.waitForNonExistence(timeout: 5))

            let createdName = "Selector Created \(appearance)"
            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            app.typeText(createdName)
            waitForValue(createdName, of: search)
            let create = app.buttons["task-category-create"]
            XCTAssertTrue(create.waitForExistence(timeout: 5))
            XCTAssertEqual(options.count, 0)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
            waitForValue(createdName, of: category)
            XCTAssertTrue(editorTitle.exists, "creating a category must not save the editor")
            app.typeKey("c", modifierFlags: [])
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            app.typeText(createdName)
            waitForValue(createdName, of: search)
            XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(options.firstMatch.label.contains(createdName))
            XCTAssertEqual(options.count, 1)
            XCTAssertFalse(create.exists, "the locally created category should now be an existing choice")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
            XCTAssertEqual(category.value as? String, createdName)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(editorTitle.waitForNonExistence(timeout: 5))
        }
    }

    @MainActor
    func testDateSelectorsInBothAppearances() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 15))
            try typeJumpLabel(of: "demo-task-vpn", in: app)
            let editorTitle = app.textFields.matching(NSPredicate(format: "value == %@", "Renew VPN certificate")).firstMatch
            XCTAssertTrue(editorTitle.waitForExistence(timeout: 5))
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())
            let daysToSunday = (8 - calendar.component(.weekday, from: today)) % 7
            let monday = calendar.date(byAdding: .day, value: (daysToSunday == 0 ? 7 : daysToSunday) + 1, to: today)!
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
            let due = calendar.date(bySettingHour: 15, minute: 0, second: 0, of: monday)!
            let pinned = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: tomorrow)!
            let fields = [
                (key: "d", identifier: "task-due", query: "next mon 3pm", date: due, timed: true),
                (key: "s", identifier: "task-start", query: "tomorrow", date: tomorrow, timed: false),
                (key: "i", identifier: "task-pinned-start", query: "tomorrow 10am", date: pinned, timed: true),
            ]
            for field in fields {
                let button = app.buttons[field.identifier]
                let before = try XCTUnwrap(button.value as? String)
                let search = app.textFields["\(field.identifier)-search"]
                app.typeKey(field.key, modifierFlags: [])
                XCTAssertTrue(search.waitForExistence(timeout: 5))
                app.typeText(field.query)
                waitForValue(field.query, of: search)
                let preview = app.staticTexts["\(field.identifier)-preview"]
                let previewText = field.timed
                    ? field.date.formatted(.dateTime.weekday(.wide).month(.wide).day().year().hour().minute())
                    : field.date.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
                waitForValue(previewText, of: preview)
                XCTAssertEqual(button.value as? String, before)
                if field.key == "d" { capture(app, "date-selector-\(appearance)") }
                app.typeKey(.escape, modifierFlags: [])
                XCTAssertTrue(search.waitForNonExistence(timeout: 5))
                XCTAssertEqual(button.value as? String, before)
                XCTAssertTrue(editorTitle.exists)

                app.typeKey(field.key, modifierFlags: [])
                XCTAssertTrue(search.waitForExistence(timeout: 5))
                app.typeText(field.query)
                waitForValue(field.query, of: search)
                app.typeKey(.return, modifierFlags: [])
                XCTAssertTrue(search.waitForNonExistence(timeout: 5))
                let selectedText = field.timed
                    ? field.date.formatted(.dateTime.month(.abbreviated).day().year().hour().minute())
                    : field.date.formatted(.dateTime.month(.abbreviated).day().year())
                waitForValue(selectedText, of: button)
                XCTAssertTrue(editorTitle.exists, "choosing a date must not save the editor")
            }
            for (key, identifier, hour) in [("i", "task-pinned-start", 15), ("d", "task-due", 16)] {
                let button = app.buttons[identifier]
                let before = try XCTUnwrap(button.value as? String)
                app.typeKey(key, modifierFlags: [])
                let search = app.textFields["\(identifier)-search"]
                XCTAssertTrue(search.waitForExistence(timeout: 5))
                let time = app.textFields["\(identifier)-time"]
                XCTAssertTrue(time.waitForExistence(timeout: 5))
                time.click()
                app.typeKey("a", modifierFlags: .command)
                app.typeText("not a time")
                waitForValue("not a time", of: time)
                app.buttons["\(identifier)-quick-tomorrow"].click()
                XCTAssertTrue(search.exists, "a quick date must reject an invalid edited clock")
                XCTAssertEqual(button.value as? String, before)
                time.click()
                app.typeKey("a", modifierFlags: .command)
                app.typeText("\(hour - 12)pm")
                waitForValue("\(hour - 12)pm", of: time)
                app.buttons["\(identifier)-quick-tomorrow"].click()
                XCTAssertTrue(search.waitForNonExistence(timeout: 5))
                let expected = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: tomorrow)!
                waitForValue(expected.formatted(.dateTime.month(.abbreviated).day().year().hour().minute()), of: button)
                XCTAssertTrue(editorTitle.exists)
            }
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(editorTitle.waitForNonExistence(timeout: 5))
        }
    }

    @MainActor
    func testSelectorKeyboardRoutingInBothAppearances() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            let dentist = app.buttons["task-done-demo-task-dentist"]
            XCTAssertTrue(dentist.waitForExistence(timeout: 15))
            dentist.click()
            XCTAssertTrue(dentist.waitForNonExistence(timeout: 5))
            try typeJumpLabel(of: "demo-task-vpn", in: app)
            let priority = app.buttons["task-priority"]
            XCTAssertTrue(priority.waitForExistence(timeout: 5))
            for (number, value) in [("1", "ASAP"), ("2", "High"), ("3", "Medium"), ("4", "Low"), ("3", "Medium")] {
                app.typeKey(number, modifierFlags: .command)
                waitForValue(value, of: priority)
            }
            app.typeKey("z", modifierFlags: [])
            XCTAssertTrue(priority.exists)
            XCTAssertFalse(dentist.exists, "z must not undo a completion while the editor is open")
            app.typeKey("p", modifierFlags: [])
            let prioritySearch = app.textFields["task-priority-search"]
            XCTAssertTrue(prioritySearch.waitForExistence(timeout: 5))
            let medium = app.buttons["task-priority-option-2"]
            let low = app.buttons["task-priority-option-3"]
            waitForValue("Highlighted", of: medium)
            app.typeKey(.downArrow, modifierFlags: [])
            waitForValue("Highlighted", of: low)
            app.typeKey("p", modifierFlags: .control)
            waitForValue("Highlighted", of: medium)
            app.typeKey("n", modifierFlags: .control)
            waitForValue("Highlighted", of: low)
            app.typeKey(.upArrow, modifierFlags: [])
            waitForValue("Highlighted", of: medium)
            app.typeKey("n", modifierFlags: .control)
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(prioritySearch.waitForNonExistence(timeout: 5))
            waitForValue("Low", of: priority)

            app.typeKey("d", modifierFlags: [])
            let dueSearch = app.textFields["task-due-search"]
            XCTAssertTrue(dueSearch.waitForExistence(timeout: 5))
            app.typeKey(.rightArrow, modifierFlags: [])
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(dueSearch.waitForNonExistence(timeout: 5))
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())
            waitForValue(today.formatted(.dateTime.month(.abbreviated).day().year()), of: app.buttons["task-due"])

            app.typeKey("s", modifierFlags: [])
            let startSearch = app.textFields["task-start-search"]
            XCTAssertTrue(startSearch.waitForExistence(timeout: 5))
            app.typeKey("2", modifierFlags: [])
            XCTAssertTrue(startSearch.waitForNonExistence(timeout: 5), "a single number on the calendar must pick its quick date")
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
            let afterTomorrow = calendar.date(byAdding: .day, value: 2, to: today)!
            waitForValue(tomorrow.formatted(.dateTime.month(.abbreviated).day().year()), of: app.buttons["task-start"])
            waitForValue(afterTomorrow.formatted(.dateTime.month(.abbreviated).day().year()), of: app.buttons["task-due"])
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(priority.waitForNonExistence(timeout: 5))
            XCTAssertFalse(dentist.exists)
            app.typeKey("z", modifierFlags: [])
            XCTAssertTrue(dentist.waitForExistence(timeout: 5), "z must work again after leaving the editor")
        }
    }

    @MainActor
    func testTaskPaneClicksInBothAppearances() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            let title = app.staticTexts["Renew VPN certificate"].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 15))
            let row = app.descendants(matching: .any).matching(identifier: "task-row-demo-task-vpn").firstMatch
            XCTAssertTrue(row.exists)
            let priority = app.buttons["task-priority"]
            title.click()
            waitForLabel("Selected task, Renew VPN certificate, Inbox", of: row)
            capture(app.windows.firstMatch, "task-selection-\(appearance)")
            let editorTitle = app.textFields.matching(NSPredicate(format: "value == %@", "Renew VPN certificate")).firstMatch
            XCTAssertTrue(editorTitle.waitForExistence(timeout: 5), "one click must open the clicked task")
            XCTAssertTrue(priority.exists)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(editorTitle.waitForNonExistence(timeout: 5))
            waitForLabel("Selected task, Renew VPN certificate, Inbox", of: row)
            app.typeKey("e", modifierFlags: [])
            XCTAssertTrue(editorTitle.waitForExistence(timeout: 5), "E must act on the task-pane selection after the editor closes")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(editorTitle.waitForNonExistence(timeout: 5))

            let done = app.buttons["task-done-demo-task-vpn"]
            XCTAssertTrue(done.isHittable)
            done.click()
            XCTAssertTrue(title.waitForNonExistence(timeout: 5), "one click on the completion circle must finish the task")
            XCTAssertTrue(done.waitForNonExistence(timeout: 5))
            XCTAssertFalse(priority.exists)
            app.typeKey("z", modifierFlags: [])
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            title.doubleClick()
            XCTAssertTrue(editorTitle.waitForExistence(timeout: 5), "a double click must open the correct task")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(editorTitle.waitForNonExistence(timeout: 5))
        }
    }

    /// Dragging an event that repeats. Dropped on its own day it asks whether this one moves or
    /// all of them; All Events moves it and `z` moves it back. Dropped on another day only this
    /// one can move, and Cancel puts the block back.
    @MainActor
    func testDraggingARepeatingEventAsksWhichToMove() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-uiAppearance", "light"]
        app.launch()
        defer { app.terminate() }
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 10))

        // The demo's time grid shows an hour in 60 points: 90 points down is an hour and a half.
        let home = standupPopoverFrame(in: app)
        let windowFrame = window.frame
        let block = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: home.minX - windowFrame.minX - 40, dy: home.midY - windowFrame.minY))
        block.press(forDuration: 0.3, thenDragTo: block.withOffset(CGVector(dx: 0, dy: 90)), withVelocity: .slow, thenHoldForDuration: 0.3)
        // Scoped to the sheet: CI's Mac also lists the dialog's buttons under a Touch Bar element.
        let thisEvent = app.sheets.buttons["This Event"]
        let allEvents = app.sheets.buttons["All Events"]
        XCTAssertTrue(allEvents.waitForExistence(timeout: 5), "a repeating event dropped on its own day should ask which to move")
        XCTAssertTrue(thisEvent.exists)
        capture(window, "move-repeating-event")
        allEvents.click()
        XCTAssertTrue(allEvents.waitForNonExistence(timeout: 5))
        XCTAssertEqual(standupPopoverFrame(in: app).midY, home.midY + 90, accuracy: 8, "All Events should move the event")

        app.typeKey("z", modifierFlags: [])
        XCTAssertEqual(standupPopoverFrame(in: app).midY, home.midY, accuracy: 2, "z should move it back")

        block.press(forDuration: 0.3, thenDragTo: block.withOffset(CGVector(dx: 220, dy: 60)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(thisEvent.waitForExistence(timeout: 5), "dropped on another day it should still ask")
        XCTAssertFalse(allEvents.exists, "a drop on another day can only move this one")
        capture(window, "move-repeating-event-other-day")
        app.sheets.buttons["Cancel"].click()
        XCTAssertTrue(thisEvent.waitForNonExistence(timeout: 5))
        XCTAssertEqual(standupPopoverFrame(in: app).midY, home.midY, accuracy: 2, "Cancel should leave it where it was")
    }

    /// Jump mode: `f` labels every item, a label opens its item, and Escape takes the labels
    /// down. The grid is a canvas the test cannot read, so labels come from the task pane's rows:
    /// one task that is also on the grid, one that is only in the pane.
    @MainActor
    func testJumpLabelsInBothAppearances() throws {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "YES", "-uiAppearance", appearance]
            app.launch()
            defer { app.terminate() }
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Book dentist appointment"].waitForExistence(timeout: 10))

            app.typeKey("c", modifierFlags: [])
            let input = app.textFields["palette-input"]
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.typeText("Jump hidden fixture #home ^none // fixture")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            let deferred = app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "task-row-", "Jump hidden fixture")).firstMatch
            XCTAssertTrue(deferred.waitForExistence(timeout: 5))
            let deferredId = String(deferred.identifier.dropFirst("task-row-".count))
            app.typeKey("g", modifierFlags: [])
            app.typeKey("t", modifierFlags: [])
            app.typeKey("g", modifierFlags: [])
            app.typeKey("g", modifierFlags: [])
            let nearTop = app.staticTexts["task-jump-demo-task-vpn"]
            let atEnd = app.staticTexts["task-jump-\(deferredId)"]
            app.typeKey("f", modifierFlags: [])
            XCTAssertTrue(nearTop.waitForExistence(timeout: 5))
            XCTAssertFalse(atEnd.exists, "a row scrolled out of view should get no label")
            capture(window, "jump-\(appearance)")

            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(nearTop.waitForNonExistence(timeout: 5))

            // Choosing an event label opens its details, by keyboard or by clicking the badge.
            for click in [false, true] {
                app.typeKey("f", modifierFlags: [])
                let eventLabel = app.staticTexts["event-jump-demo-event-offsite"]
                XCTAssertTrue(eventLabel.waitForExistence(timeout: 5))
                if click {
                    app.buttons["Today"].hover()
                    eventLabel.hover()
                    eventLabel.click()
                } else {
                    let keys = try XCTUnwrap(eventLabel.value as? String).lowercased()
                    for key in keys { app.typeKey(String(key), modifierFlags: []) }
                }
                XCTAssertTrue(app.buttons["Edit…"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Half Moon Bay"].exists)
                capture(window, "jump-event-\(click ? "click" : "key")-\(appearance)")
                app.typeKey(.escape, modifierFlags: [])
                XCTAssertTrue(app.buttons["Edit…"].waitForNonExistence(timeout: 5))
            }

            // A task on the calendar and in the pane, then one in the pane only.
            try jump(to: "demo-task-pr", titled: "Review auth service PR", in: app)
            try jump(to: "demo-task-vpn", titled: "Renew VPN certificate", in: app)

            // Each `f` labels the view as it is then. `G` in the task pane scrolls the list to its end.
            app.typeKey("g", modifierFlags: [])
            app.typeKey("t", modifierFlags: [])
            app.typeKey("g", modifierFlags: .shift)
            let pane = app.scrollViews["task-pane-scroll"]
            XCTAssertTrue(deferred.isHittable)
            XCTAssertGreaterThanOrEqual(deferred.frame.minY, pane.frame.minY + 34)
            XCTAssertLessThanOrEqual(deferred.frame.maxY, pane.frame.maxY)
            try jump(to: deferredId, titled: "Jump hidden fixture", in: app) {
                XCTAssertFalse(nearTop.exists, "a row scrolled out of view should get no label")
            }

            // `g g` scrolls the list back to its start. Its first row stops under the pinned
            // section header, so the check is on the second task.
            app.typeKey("g", modifierFlags: [])
            app.typeKey("g", modifierFlags: [])
            app.typeKey("f", modifierFlags: [])
            let second = app.staticTexts["task-jump-demo-task-offsite"]
            XCTAssertTrue(second.waitForExistence(timeout: 5))
            XCTAssertFalse(atEnd.exists, "a row scrolled out of view should get no label")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(second.waitForNonExistence(timeout: 5))

            // `G` on the calendar scrolls the grid down to the last block of these days, which
            // leaves earlier blocks cut off at the top or out of view.
            app.typeKey("g", modifierFlags: [])
            app.typeKey("c", modifierFlags: [])
            app.typeKey("g", modifierFlags: .shift)
            app.typeKey("f", modifierFlags: [])
            let anyLabel = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'task-jump-'")).firstMatch
            XCTAssertTrue(anyLabel.waitForExistence(timeout: 5))
            capture(window, "jump-scrolled-\(appearance)")
        }
    }

    /// `f`, then the label on the task's row in the pane, which opens the task: the editor's
    /// title says which task the label chose. `whileLabelled` runs with the labels up.
    @MainActor
    private func jump(
        to id: String, titled title: String, in app: XCUIApplication, whileLabelled: () -> Void = {}
    ) throws {
        try typeJumpLabel(of: id, in: app, whileLabelled: whileLabelled)
        let editorTitle = app.textFields.matching(NSPredicate(format: "value == %@", title)).firstMatch
        XCTAssertTrue(editorTitle.waitForExistence(timeout: 5), "the label should open \(title)")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(editorTitle.waitForNonExistence(timeout: 5))
    }

    /// The frame of the Standup's detail popover, which points at the event's block from the
    /// block's right. The grid is a canvas the test cannot read, so this is how it finds the
    /// block: search selects the event, Return opens the popover, Escape closes it.
    @MainActor
    private func standupPopoverFrame(in app: XCUIApplication) -> CGRect {
        app.typeKey("/", modifierFlags: [])
        let input = app.textFields.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("Standup")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(input.waitForNonExistence(timeout: 5))
        app.typeKey(.return, modifierFlags: [])
        let edit = app.buttons["Edit…"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        let frame = app.popovers.firstMatch.frame
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(edit.waitForNonExistence(timeout: 5))
        return frame
    }

    /// Presses `f`, then types the label on the task's row in the pane.
    @MainActor
    private func openTaskRow(_ title: String, in app: XCUIApplication) {
        let pane = app.scrollViews["task-pane-scroll"]
        XCTAssertTrue(pane.waitForExistence(timeout: 5))
        let row = pane.staticTexts[title].firstMatch
        revealTaskRow(row, in: pane)
        row.click()
    }

    @MainActor
    private func revealTaskRow(_ row: XCUIElement, in pane: XCUIElement) {
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        var delta: CGFloat = 180
        for _ in 0..<8 {
            if row.exists {
                let frame = row.frame
                if row.isHittable, frame.minY >= pane.frame.minY + 34, frame.maxY <= pane.frame.maxY { break }
                delta = frame.minY < pane.frame.minY + 34 ? 180 : -180
            }
            pane.scroll(byDeltaX: 0, deltaY: delta)
        }
        XCTAssertTrue(row.isHittable)
        XCTAssertGreaterThanOrEqual(row.frame.minY, pane.frame.minY + 34)
        XCTAssertLessThanOrEqual(row.frame.maxY, pane.frame.maxY)
    }

    @MainActor
    private func typeJumpLabel(of id: String, in app: XCUIApplication, whileLabelled: () -> Void = {}) throws {
        let pane = app.scrollViews["task-pane-scroll"]
        XCTAssertTrue(pane.waitForExistence(timeout: 5))
        revealTaskRow(pane.buttons["task-done-\(id)"], in: pane)
        app.typeKey("f", modifierFlags: [])
        let label = app.staticTexts["task-jump-\(id)"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        whileLabelled()
        let keys = try XCTUnwrap(label.value as? String).lowercased()
        XCTAssertFalse(keys.isEmpty)
        for key in keys {
            app.typeKey(String(key), modifierFlags: [])
        }
        XCTAssertTrue(label.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func waitForValue(_ value: String, of element: XCUIElement) {
        wait(for: [expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)], timeout: 5)
    }

    @MainActor
    private func waitForLabel(_ label: String, of element: XCUIElement) {
        wait(for: [expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: element)], timeout: 5)
    }

    @MainActor
    private func capture(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
