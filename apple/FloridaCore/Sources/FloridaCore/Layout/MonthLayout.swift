import Foundation

public enum MonthLayout {
    public static let daysPerWeek = 7
    public static let weekCount = 6

    public static func weeks(in range: Range<Date>, calendar: Calendar) -> [[Date]] {
        let days = DateNavigation.days(in: range, calendar: calendar)
        return stride(from: 0, to: days.count, by: daysPerWeek).map {
            Array(days[$0..<min($0 + daysPerWeek, days.count)])
        }
    }

    public static func shifting(_ date: Date, by months: Int, calendar: Calendar) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .month, value: months, to: date) ?? date)
    }

    public static func start(of date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    public static func pages(around month: Date, including destination: Date? = nil, calendar: Calendar) -> [Date] {
        let center = start(of: month, calendar: calendar)
        let previous = shifting(center, by: -1, calendar: calendar)
        let next = shifting(center, by: 1, calendar: calendar)
        let target = destination.map { start(of: $0, calendar: calendar) } ?? center
        return [min(previous, target), center, max(next, target)]
    }

    public static func coveredDays(
        start: Date, end: Date, allDay: Bool, in grid: Range<Date>, calendar: Calendar
    ) -> [Date] {
        guard start < end else { return [] }
        let range = allDay ? AllDayDate.localDays(start: start, end: end, calendar: calendar) : start..<end
        let lower = max(range.lowerBound, grid.lowerBound)
        let upper = min(range.upperBound, grid.upperBound)
        guard lower < upper else { return [] }
        return DateNavigation.days(in: lower..<upper, calendar: calendar)
    }

    public struct Packing: Equatable, Sendable {
        public let allDay: Int
        public let timed: Int
        public let overflow: Int

        public init(allDay: Int, timed: Int, reserved: Int = 0, limit: Int = 4) {
            let capacity = max(0, limit - reserved)
            self.allDay = min(capacity, allDay)
            self.timed = min(capacity - self.allDay, timed)
            overflow = allDay + timed - self.allDay - self.timed
        }
    }
}
