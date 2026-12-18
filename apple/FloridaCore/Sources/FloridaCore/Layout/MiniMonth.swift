import Foundation

public struct MiniMonth: Sendable {
    public let calendar: Calendar
    public private(set) var selectedDay: Date

    public init(selectedDay: Date, calendar: Calendar) {
        self.calendar = calendar
        self.selectedDay = calendar.startOfDay(for: selectedDay)
    }

    public var month: Date { MonthLayout.start(of: selectedDay, calendar: calendar) }

    public var range: Range<Date> {
        DateNavigation.visibleRange(for: .month, anchor: month, calendar: calendar)
    }

    public var weeks: [[Date]] { MonthLayout.weeks(in: range, calendar: calendar) }

    public mutating func moveDay(by offset: Int) {
        select(DateNavigation.shift(selectedDay, by: offset, calendar: calendar))
    }

    public mutating func moveMonth(by offset: Int) {
        select(MonthLayout.shifting(selectedDay, by: offset, calendar: calendar))
    }

    public mutating func select(_ date: Date) {
        selectedDay = calendar.startOfDay(for: date)
    }

    public func eventCalendarsByDay(_ events: [CalendarEvent]) -> [Date: [String]] {
        let grid = range
        var result: [Date: [String]] = [:]
        for event in events.sorted(by: { ($0.startAt ?? .distantPast, $0.id) < ($1.startAt ?? .distantPast, $1.id) }) {
            guard event.isVisible, !event.isDeclined, let start = event.startAt, let end = event.endAt else { continue }
            for day in MonthLayout.coveredDays(start: start, end: end, allDay: event.allDay, in: grid, calendar: calendar) {
                if result[day, default: []].count < 3 && !result[day, default: []].contains(event.calendarId) {
                    result[day, default: []].append(event.calendarId)
                }
            }
        }
        return result
    }
}
