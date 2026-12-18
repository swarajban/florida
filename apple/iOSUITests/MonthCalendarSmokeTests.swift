import CoreGraphics
import XCTest

final class MonthCalendarSmokeTests: XCTestCase {
    @MainActor
    func testSwipeToNextMonthAndOpenDay() {
        let app = XCUIApplication()
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
        app.launchArguments = ["-demoData", "YES", "-uiTab", "agenda", "-uiAppearance", "light",
                               "-uiAgendaMode", "month", "-demoNow", ISO8601DateFormatter().string(from: now),
                               "-uiAgendaWidth", "565"]
        addTeardownBlock { @MainActor in
            self.capture(app, "month-swipe-teardown")
            app.terminate()
        }
        app.launch()
        let grid = app.scrollViews.matching(identifier: "agenda-month-grid").firstMatch
        let heading = app.buttons["Go to day"]
        let showsDecember = grid.waitForExistence(timeout: 5) && heading.value as? String == "December 2026"
        if !showsDecember {
            capture(app, "month-swipe-initial-assertion")
            print("Initial: grid=\(grid.frame), title=\(String(describing: heading.value))")
        }
        XCTAssertTrue(showsDecember, "Expected the wide December grid")
        guard showsDecember else { return }

        grid.swipeLeft()
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "January 2027"),
                                                object: heading)
        let advanced = XCTWaiter.wait(for: [settled], timeout: 5) == .completed
        if !advanced {
            capture(app, "month-swipe-title-assertion")
            print("After swipe: grid=\(grid.frame), title=\(String(describing: heading.value))")
        }
        XCTAssertTrue(advanced, "Swiping left must settle on January 2027")
        guard advanced else { return }
        capture(app, "month-swipe-january")

        let day = app.buttons["month-day-8"]
        let canTapDay = day.exists && day.isHittable
        if !canTapDay {
            capture(app, "month-swipe-cell-assertion")
            print("After settling: grid=\(grid.frame), day=\(day.frame), hittable=\(day.isHittable)")
        }
        XCTAssertTrue(canTapDay, "January's grid must be tappable")
        guard canTapDay else { return }
        let selectedDate = day.label
        day.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.12)).tap()
        let hours = app.scrollViews["day-grid-hours"]
        let openedDay = hours.waitForExistence(timeout: 5) && heading.value as? String == selectedDate
        if !openedDay {
            capture(app, "month-swipe-day-assertion")
            print("Day drill-down: hours=\(hours.frame), title=\(String(describing: heading.value)), expected=\(selectedDate)")
        }
        XCTAssertTrue(openedDay, "Tapping a day after paging must open that date in Day view")
    }

    @MainActor
    func testMonthAppearsAtWideWidthAndOpensSelectedDay() {
        let app = XCUIApplication()
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
        app.launchArguments = ["-demoData", "YES", "-uiTab", "agenda", "-uiAppearance", "light",
                               "-uiAgendaMode", "list", "-demoNow", ISO8601DateFormatter().string(from: now)]
        addTeardownBlock { @MainActor in
            self.capture(app, "agenda-month-teardown")
            app.terminate()
        }
        let picker = app.segmentedControls["agenda-mode"]
        let month = picker.buttons["Month"]
        app.launch()
        let compactPicker = picker.waitForExistence(timeout: 5)
        if !compactPicker || month.exists {
            capture(app, "agenda-month-portrait-assertion")
            print("Compact: app=\(app.frame), picker=\(picker.frame), Month exists=\(month.exists)")
        }
        XCTAssertTrue(compactPicker && !month.exists, "Month must not appear at the phone's portrait width")
        guard compactPicker, !month.exists else { return }
        app.terminate()

        app.launchArguments += ["-uiAgendaWidth", "565"]
        app.launch()
        let offersMonth = month.waitForExistence(timeout: 5) && month.isHittable
        if !offersMonth {
            capture(app, "agenda-month-segment-assertion")
            print("Wide: app=\(app.frame), picker=\(picker.frame), Month exists=\(month.exists), hittable=\(month.isHittable)")
        }
        XCTAssertTrue(offersMonth, "Month must be selectable at the unfolded width")
        guard offersMonth else { return }
        month.tap()

        let day = app.buttons["month-day-17"]
        let event = app.buttons.matching(identifier: "month-event-demo-event-offsite").firstMatch
        let showsMonth = event.waitForExistence(timeout: 5) && day.isHittable
        if !showsMonth {
            capture(app, "agenda-month-grid-assertion")
            print("Month grid: selected=\(month.isSelected), day exists=\(day.exists), day frame=\(day.frame), event exists=\(event.exists)")
        }
        XCTAssertTrue(showsMonth, "Month must show a day and a locally seeded calendar event")
        guard showsMonth else { return }
        capture(app, "agenda-month-wide")

        let selectedDate = day.label
        day.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.12)).tap()
        let dayMode = picker.buttons["Day"]
        let hours = app.scrollViews["day-grid-hours"]
        let heading = app.buttons["Go to day"]
        let openedDay = hours.waitForExistence(timeout: 5) && dayMode.isSelected && heading.value as? String == selectedDate
        if !openedDay {
            capture(app, "agenda-month-day-assertion")
            print("Day drill-down: selected=\(dayMode.isSelected), hours exists=\(hours.exists), date=\(String(describing: heading.value)), expected=\(selectedDate)")
        }
        XCTAssertTrue(openedDay, "Tapping a month day must open Day view")
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
