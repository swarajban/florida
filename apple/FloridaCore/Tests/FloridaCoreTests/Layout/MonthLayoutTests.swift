import Foundation
import Testing
import FloridaCore

struct MonthLayoutTests {
    @Test func monthAvailabilityPreservesPreferenceWhenNarrowed() {
        let selected = AgendaMode.month
        #expect(!AgendaMode.available(atWidth: 440).contains(.month))
        #expect(!AgendaMode.available(atWidth: 549).contains(.month))
        #expect(AgendaMode.available(atWidth: 550).contains(.month))
        #expect(AgendaMode.available(atWidth: 565).contains(.month))
        #expect(selected.displayed(atWidth: 565) == .month)
        #expect(selected.displayed(atWidth: 440) == .threeDays)
        #expect(selected.displayed(atWidth: 565) == .month)
        #expect(AgendaMode.day.displayed(atWidth: 440) == .day)
    }

    @Test func sixMondayFirstWeeksAcrossDST() {
        let calendar = PacificTestCalendar.calendar
        let range = DateNavigation.visibleRange(for: .month, anchor: PacificTestCalendar.date(2026, 11, 15), calendar: calendar)
        let weeks = MonthLayout.weeks(in: range, calendar: calendar)
        #expect(weeks.count == 6)
        #expect(weeks.allSatisfy { $0.count == 7 })
        #expect(weeks.first?.first == PacificTestCalendar.date(2026, 10, 26))
        #expect(weeks[1].first == PacificTestCalendar.date(2026, 11, 2))
        #expect(weeks.last?.last == PacificTestCalendar.date(2026, 12, 6))
    }

    @Test func coversLocalDaysWithoutRepeatingAtExclusiveEnd() {
        let calendar = PacificTestCalendar.calendar
        let first = PacificTestCalendar.date(2026, 11, 1)
        let second = PacificTestCalendar.date(2026, 11, 2)
        let third = PacificTestCalendar.date(2026, 11, 3)
        let grid = first..<third
        let days = MonthLayout.coveredDays(start: first.addingTimeInterval(-3600), end: second,
                                           allDay: false, in: grid, calendar: calendar)
        #expect(days == [first])
        let allDay = MonthLayout.coveredDays(start: AllDayDate.storedInstant(forLocalDay: second, calendar: calendar),
                                             end: AllDayDate.storedInstant(forLocalDay: third, calendar: calendar),
                                             allDay: true, in: grid, calendar: calendar)
        #expect(allDay == [second])
    }

    @Test func packingPrioritizesAllDayAndCountsHiddenChips() {
        let packed = MonthLayout.Packing(allDay: 2, timed: 5, reserved: 1)
        #expect(packed.allDay == 2 && packed.timed == 1 && packed.overflow == 4)
        let full = MonthLayout.Packing(allDay: 6, timed: 2)
        #expect(full.allDay == 4 && full.timed == 0 && full.overflow == 4)
        let noRoom = MonthLayout.Packing(allDay: 2, timed: 1, reserved: 5)
        #expect(noRoom.allDay == 0 && noRoom.timed == 0 && noRoom.overflow == 3)
        #expect(MonthLayout.Packing(allDay: 1, timed: 2).overflow == 0)
    }

    @Test func monthShiftClampsToShorterMonthAndCrossesYear() {
        let calendar = PacificTestCalendar.calendar
        #expect(MonthLayout.shifting(PacificTestCalendar.date(2026, 1, 31), by: 1, calendar: calendar)
                == PacificTestCalendar.date(2026, 2, 28))
        #expect(MonthLayout.shifting(PacificTestCalendar.date(2026, 1, 1), by: -1, calendar: calendar)
                == PacificTestCalendar.date(2025, 12, 1))
    }

    @Test func pagingUsesStableMonthStartsAcrossYearAndFebruary() {
        let calendar = PacificTestCalendar.calendar
        let january = PacificTestCalendar.date(2027, 1, 31)
        #expect(MonthLayout.pages(around: january, calendar: calendar) == [
            PacificTestCalendar.date(2026, 12, 1), PacificTestCalendar.date(2027, 1, 1),
            PacificTestCalendar.date(2027, 2, 1),
        ])
        #expect(MonthLayout.pages(around: january, including: PacificTestCalendar.date(2027, 2, 28), calendar: calendar)
                == MonthLayout.pages(around: january, calendar: calendar))
    }

    @Test func distantJumpTakesOnlyTheEdgeSlotInItsDirection() {
        let calendar = PacificTestCalendar.calendar
        let july = PacificTestCalendar.date(2027, 7, 1)
        let january = PacificTestCalendar.date(2027, 1, 31)
        #expect(MonthLayout.pages(around: july, including: january, calendar: calendar) == [
            PacificTestCalendar.date(2027, 1, 1), july, PacificTestCalendar.date(2027, 8, 1),
        ])
        #expect(MonthLayout.pages(around: january, including: july, calendar: calendar) == [
            PacificTestCalendar.date(2026, 12, 1), PacificTestCalendar.date(2027, 1, 1), july,
        ])
    }
}
