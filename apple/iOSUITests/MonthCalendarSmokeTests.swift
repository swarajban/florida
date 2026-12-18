import CoreGraphics
import XCTest

final class MonthCalendarSmokeTests: XCTestCase {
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
