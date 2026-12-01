import Foundation

/// A timed block being dragged up or down a time grid: where it starts once the pointer has moved.
/// The block keeps its length, lands on a slot boundary, and stays inside the day.
public struct BlockDrag: Hashable, Sendable {
    /// Wall-clock minutes since midnight when the drag began.
    public let startMinute: Int
    public let durationMinutes: Int

    public init(startMinute: Int, durationMinutes: Int) {
        self.startMinute = startMinute
        self.durationMinutes = max(0, durationMinutes)
    }

    /// The start after the pointer moved `translation` points down (negative: up). Less than half
    /// a slot leaves the block where it was, so a slip of the hand does not move a 9:05 meeting
    /// to 9:00; from there the start is the slot boundary nearest to where the block was dragged.
    public func startMinute(movedBy translation: Double, grid: TimeGrid) -> Int {
        let slot = max(1, grid.slotMinutes)
        let moved = translation / grid.hourHeight * 60
        guard abs(moved) >= Double(slot) / 2 else { return startMinute }
        let snapped = Int(((Double(startMinute) + moved) / Double(slot)).rounded()) * slot
        let latest = max(0, DayLayout.minutesPerDay - durationMinutes)
        return min(max(snapped, 0), latest - latest % slot)
    }

    /// `minute` of `day` on the wall clock. A time a daylight-saving change skips is the next one
    /// that exists; one it repeats is the first of the two.
    public static func date(onDay day: Date, minute: Int, calendar: Calendar) -> Date {
        let dayStart = calendar.startOfDay(for: day)
        let clamped = min(max(minute, 0), DayLayout.minutesPerDay - 1)
        return calendar.date(
            bySettingHour: clamped / 60, minute: clamped % 60, second: 0, of: dayStart,
            matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward) ?? dayStart
    }
}

public struct GridBlockDrag: Sendable {
    public struct Slot: Equatable, Sendable {
        public let dayIndex: Int
        public let startMinute: Int

        public init(dayIndex: Int, startMinute: Int) {
            self.dayIndex = dayIndex
            self.startMinute = startMinute
        }

        public func dates(onDay day: Date, duration: TimeInterval, calendar: Calendar) -> (start: Date, end: Date) {
            let start = BlockDrag.date(onDay: day, minute: startMinute, calendar: calendar)
            return (start, start.addingTimeInterval(duration))
        }
    }

    public let home: Slot
    public let grab: CGPoint
    private let spanMinutes: Int

    public init(home: Slot, grab: CGPoint, spanMinutes: Int) {
        self.home = home
        self.grab = grab
        self.spanMinutes = spanMinutes
    }

    public func target(
        at finger: CGPoint, grid: TimeGrid, gutterWidth: Double, columnWidth: Double, visibleDays: Range<Int>
    ) -> Slot {
        guard columnWidth > 0, !visibleDays.isEmpty else { return home }
        let column = floor((Double(finger.x) - gutterWidth) / columnWidth)
        let dayIndex = Int(min(max(column, Double(visibleDays.lowerBound)), Double(visibleDays.upperBound - 1)))
        let dy = Double(finger.y - grab.y)
        let homeY = grid.y(forMinute: home.startMinute)
        let slot = max(1, grid.slotMinutes)
        let latest = max(0, DayLayout.minutesPerDay - spanMinutes)
        let latestSlot = latest - latest % slot
        let minute = min(grid.snappedMinute(forY: homeY + dy), latestSlot)
        if dayIndex == home.dayIndex,
           abs(dy) < 4 || minute == min(grid.snappedMinute(forY: homeY), latestSlot) {
            return home
        }
        return Slot(dayIndex: dayIndex, startMinute: minute)
    }
}
