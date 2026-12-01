import Foundation
import Testing
@testable import FloridaCore

@Suite struct GridBlockDragTests {
    let grid = TimeGrid(hourHeight: 60, slotMinutes: 15)
    let drag = GridBlockDrag(
        home: .init(dayIndex: 7, startMinute: 9 * 60 + 10),
        grab: CGPoint(x: 826, y: 573), spanMinutes: 45)

    private func target(_ x: Double, _ y: Double, visible: Range<Int> = 7..<10) -> GridBlockDrag.Slot {
        drag.target(at: CGPoint(x: x, y: y), grid: grid, gutterWidth: 50, columnWidth: 100, visibleDays: visible)
    }

    @Test func crossingAColumnUsesTheFingerRatherThanTheOverlappingBlocksCenter() {
        #expect(target(849.9, 573) == drag.home)
        #expect(target(850, 573) == .init(dayIndex: 8, startMinute: 9 * 60 + 15))
        #expect(target(950, 588) == .init(dayIndex: 9, startMinute: 9 * 60 + 30))
        #expect(target(749.9, 573, visible: 6..<9) == .init(dayIndex: 6, startMinute: 9 * 60 + 15))
    }

    @Test func liftAndReleaseOrReturnHomeKeepsTheOriginalUnsnappedTime() {
        #expect(target(826, 573) == drag.home)
        #expect(target(826, 570) == drag.home)
        #expect(target(826, 593) == .init(dayIndex: 7, startMinute: 9 * 60 + 30))
        #expect(target(826, 578) == drag.home)
    }

    @Test func snappingUsesTravelFromTheGrabInsteadOfTheFingersAbsoluteHour() {
        #expect(target(826, 580.4) == drag.home)
        #expect(target(826, 585.5) == .init(dayIndex: 7, startMinute: 9 * 60 + 30))
        #expect(target(826, 568) == .init(dayIndex: 7, startMinute: 9 * 60))
    }

    @Test func staysInTheVisibleWindowAndWithinTheDay() {
        #expect(target(0, -100) == .init(dayIndex: 7, startMinute: 0))
        #expect(target(2_000, 2_000) == .init(dayIndex: 9, startMinute: 23 * 60 + 15))
        #expect(target(2_000, 2_000, visible: 7..<8) == .init(dayIndex: 7, startMinute: 23 * 60 + 15))
        let odd = GridBlockDrag(home: drag.home, grab: drag.grab, spanMinutes: 50)
        #expect(odd.target(at: CGPoint(x: 950, y: 2_000), grid: grid, gutterWidth: 50, columnWidth: 100,
                           visibleDays: 7..<10) == .init(dayIndex: 9, startMinute: 23 * 60))
    }

    @Test func aCrossDayDropUsesTheDestinationWallClockAndPreservesElapsedDuration() {
        let day = PacificTestCalendar.date(2026, 3, 8)
        let range = target(850, 573).dates(onDay: day, duration: 45 * 60 + 12, calendar: PacificTestCalendar.calendar)
        #expect(range.start == PacificTestCalendar.date(2026, 3, 8, 9, 15))
        #expect(range.end.timeIntervalSince(range.start) == 45 * 60 + 12)
    }
}
