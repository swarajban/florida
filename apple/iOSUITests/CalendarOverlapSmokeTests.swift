import XCTest
import UIKit

final class CalendarOverlapSmokeTests: XCTestCase {
    @MainActor
    func testThreeDayMeetingsStayWideAndOpenOnTap() {
        let app = XCUIApplication()
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
        app.launchArguments = ["-demoData", "YES", "-uiCalendarOverlapDemo", "YES", "-uiTab", "agenda",
                               "-uiAppearance", "dark", "-uiAgendaMode", "threeDays",
                               "-demoNow", ISO8601DateFormatter().string(from: now)]
        addTeardownBlock { @MainActor in
            self.capture(app, "calendar-overlap-teardown")
            app.terminate()
        }
        app.launch()

        let ids = ["sync", "review", "planning", "intake", "handoff", "check-in"]
        let events = ids.map { app.descendants(matching: .any)["grid-event-overlap-\($0)"].firstMatch }
        let rear = events[0]
        let loaded = rear.waitForExistence(timeout: 8)
        let bounds = events.map { $0.exists ? $0.frame : .zero }
        let wide = bounds.allSatisfy { $0.width >= 44 }
        if !wide || !loaded {
            capture(app, "calendar-overlap-width-or-hit-assertion")
            print("Overlap frames: \(Array(zip(ids, bounds))); app=\(app.frame)")
        }
        XCTAssertTrue(loaded && wide, "Short meetings must each have a frame at least 44 points wide")
        guard loaded, wide else { return }

        capture(app, "calendar-overlap-after")
        let exposedEdge = rear.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.78))
        exposedEdge.tap()
        let detail = app.buttons["event-location-overlap-sync"]
        let opened = detail.waitForExistence(timeout: 5)
        if !opened {
            capture(app, "calendar-overlap-tap-assertion")
            print("Overlap tap did not open Team sync; frame=\(bounds[0]); point=\(exposedEdge.screenPoint); event sheet=\(app.navigationBars["Event"].exists)")
        }
        XCTAssertTrue(opened, "Tapping the exposed edge of a rear meeting opens its details")
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
