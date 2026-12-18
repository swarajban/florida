import Foundation
import Testing
@testable import FloridaCore

struct MiniMonthTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    @Test func cursorClampsAcrossMonthsAndMovesByLocalDays() {
        var month = MiniMonth(selectedDay: date(1, 31, hour: 16), calendar: calendar)
        #expect(month.selectedDay == date(1, 31))
        month.moveMonth(by: 1)
        #expect(month.selectedDay == date(2, 29))
        month.moveDay(by: 1)
        #expect(month.selectedDay == date(3, 1))
        #expect(month.month == date(3, 1))
        #expect(month.range.lowerBound == date(2, 26))
        #expect(month.weeks.map(\.count) == [7, 7, 7, 7, 7, 7])
        month.select(date(3, 10, hour: 18))
        month.moveDay(by: 1)
        #expect(month.selectedDay == date(3, 11))
        month.moveMonth(by: -1)
        #expect(month.selectedDay == date(2, 11))
    }

    @Test func dotsAreDistinctOrderedAndCapped() {
        let month = MiniMonth(selectedDay: date(3, 1), calendar: calendar)
        func event(_ id: String, _ calendarID: String, hour: Int, response: String? = nil,
                   status: String = "confirmed", deleted: Bool = false) -> CalendarEvent {
            CalendarEvent(id: id, calendarId: calendarID, googleId: id, status: status,
                          startAt: date(3, 2, hour: hour), endAt: date(3, 2, hour: hour + 1),
                          responseStatus: response, updatedAt: date(3, 2), deletedAt: deleted ? date(3, 2) : nil)
        }
        let dots = month.eventCalendarsByDay([
            event("z", "fourth", hour: 8), event("a", "first", hour: 6), event("declined", "hidden", hour: 1, response: "declined"),
            event("c", "third", hour: 8), event("b", "second", hour: 8), event("duplicate", "first", hour: 7),
            event("cancelled", "hidden", hour: 2, status: "cancelled"), event("deleted", "hidden", hour: 3, deleted: true),
        ])
        #expect(dots == [date(3, 2): ["first", "second", "third"]])
    }

    @Test func dotsRespectAllDayDatesAndExclusiveEnds() {
        let month = MiniMonth(selectedDay: date(3, 1), calendar: calendar)
        let allDay = CalendarEvent(id: "a", calendarId: "all-day", googleId: "a",
                                   startAt: date(2, 25).addingTimeInterval(-8 * 3600),
                                   endAt: date(2, 27).addingTimeInterval(-8 * 3600),
                                   allDay: true, updatedAt: date(2, 25))
        let overnight = CalendarEvent(id: "b", calendarId: "timed", googleId: "b",
                                      startAt: date(3, 9, hour: 23), endAt: date(3, 11), updatedAt: date(3, 9))
        #expect(month.eventCalendarsByDay([allDay, overnight]) == [
            date(2, 26): ["all-day"], date(3, 9): ["timed"], date(3, 10): ["timed"],
        ])
    }
}
