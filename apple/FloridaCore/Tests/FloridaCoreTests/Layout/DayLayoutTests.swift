import Foundation
import Testing
@testable import FloridaCore

@Suite struct DayLayoutTests {
    let calendar = PacificTestCalendar.calendar
    /// Wednesday 2026-11-04, a plain PST day.
    let day = PacificTestCalendar.date(2026, 11, 4)

    func item(_ id: String, _ start: (Int, Int), _ end: (Int, Int), dayOffset: Int = 0, endDayOffset: Int? = nil) -> LayoutItem<String> {
        LayoutItem(
            id: id,
            start: PacificTestCalendar.date(2026, 11, 4 + dayOffset, start.0, start.1),
            end: PacificTestCalendar.date(2026, 11, 4 + (endDayOffset ?? dayOffset), end.0, end.1))
    }

    func frames(_ items: [LayoutItem<String>], day: Date? = nil, minimumMinutes: Int = 15) -> [String: LayoutFrame<String>] {
        let result = DayLayout.layout(items, day: day ?? self.day, calendar: calendar, minimumMinutes: minimumMinutes)
        return Dictionary(uniqueKeysWithValues: result.map { ($0.id, $0) })
    }

    @Test func itemsAfterAShortDaysMidnightAreNotLaidOutOnIt() throws {
        // Cuba's DST starts 2026-03-08 at 00:00, so that Sunday begins at 01:00 and is 23 hours long.
        var havana = Calendar(identifier: .gregorian)
        havana.timeZone = TimeZone(identifier: "America/Havana")!
        let sunday = havana.startOfDay(for: havana.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!)
        try #require(havana.component(.hour, from: sunday) == 1, "expected the Havana DST change at midnight")
        let monday = sunday.addingTimeInterval(23 * 3600)
        try #require(havana.component(.day, from: monday) == 9 && havana.component(.hour, from: monday) == 0)

        let result = DayLayout.layout([
            LayoutItem(id: "late", start: sunday.addingTimeInterval(21 * 3600), end: sunday.addingTimeInterval(22 * 3600)),
            // 00:00–00:30 Monday: inside Sunday's column when its end is computed as 01:00 + 24 h.
            LayoutItem(id: "mon-early", start: monday, end: monday.addingTimeInterval(30 * 60)),
        ], day: sunday, calendar: havana)
        #expect(result.map(\.id) == ["late"])
        #expect(result.first?.startMinute == 22 * 60 && result.first?.endMinute == 23 * 60)
    }

    @Test func emptyInputGivesEmptyOutput() {
        #expect(DayLayout.layout([LayoutItem<String>](), day: day, calendar: calendar).isEmpty)
    }

    @Test func nonOverlappingItemsEachGetTheFullWidth() {
        let result = frames([item("a", (9, 0), (10, 0)), item("b", (10, 0), (11, 0)), item("c", (14, 0), (15, 30))])
        #expect(result.count == 3)
        for frame in result.values {
            #expect(frame.column == 0)
            #expect(frame.columnCount == 1)
        }
        #expect(result["a"]?.startMinute == 540)
        #expect(result["a"]?.endMinute == 600)
        #expect(result["c"]?.startMinute == 840)
        #expect(result["c"]?.endMinute == 930)
    }

    @Test func twoOverlappingItemsSplitIntoTwoColumns() {
        let result = frames([item("a", (9, 0), (10, 0)), item("b", (9, 30), (10, 30))])
        #expect(result["a"]?.column == 0)
        #expect(result["b"]?.column == 1)
        #expect(result["a"]?.columnCount == 2)
        #expect(result["b"]?.columnCount == 2)
        #expect(result["a"]?.horizontalBounds(in: 120, minimumWidth: 44).width == 58)
        #expect(result["b"]?.horizontalBounds(in: 120, minimumWidth: 44).x == 61)
        #expect(result["b"]?.horizontalBounds(in: 120, minimumWidth: 44).cascades == false)
        #expect(result["b"]?.horizontalBounds(in: 80, minimumWidth: 44).cascades == true)
    }

    @Test func december16ShortMeetingsStayWideAndTheAfternoonReclaimsFreeLanes() throws {
        let day = PacificTestCalendar.date(2026, 12, 16)
        func event(_ id: String, _ startHour: Int, _ startMinute: Int, _ endHour: Int, _ endMinute: Int) -> LayoutItem<String> {
            LayoutItem(id: id, start: PacificTestCalendar.date(2026, 12, 16, startHour, startMinute),
                       end: PacificTestCalendar.date(2026, 12, 16, endHour, endMinute))
        }
        let result = DayLayout.layout([
            event("background", 9, 0, 15, 30), event("sync", 9, 30, 11, 0),
            event("review", 9, 45, 11, 15), event("planning", 10, 0, 11, 30),
            event("intake", 10, 15, 11, 0), event("handoff", 10, 30, 11, 30),
            event("check-in", 13, 0, 13, 30),
        ], day: day, calendar: calendar)
        #expect(result.map(\.id) == ["background", "sync", "review", "planning", "intake", "handoff", "check-in"])
        #expect(result.map(\.columnSpan) == [1, 1, 1, 1, 1, 1, 5])
        let bounds = result.map { $0.horizontalBounds(in: 120, minimumWidth: DayLayout.minimumReadableWidth) }
        #expect(bounds.allSatisfy { $0.cascades && $0.width >= 44 && $0.x + $0.width <= 120 })
        #expect(zip(bounds, bounds.dropFirst()).prefix(5).allSatisfy { $0.x < $1.x && $0.x + $0.width > $1.x })
        let afternoon = try #require(bounds.last)
        #expect(afternoon.width > 100)
        #expect(afternoon.x + afternoon.width == 119)
    }

    @Test func nestedChainStopsExpansionAtAnyCollisionDuringTheDisplayedSpan() throws {
        let result = frames([
            item("outer", (9, 0), (12, 0)), item("chain-a", (9, 15), (10, 0)),
            item("nested", (9, 30), (9, 45)), item("chain-b", (9, 45), (10, 15)),
            item("after", (10, 15), (11, 0)),
        ])
        let chainA = try #require(result["chain-a"])
        let chainB = try #require(result["chain-b"])
        let after = try #require(result["after"])
        #expect(chainA.column == 1 && chainA.columnSpan == 1)
        #expect(chainB.column == 2 && chainB.columnSpan == 1)
        #expect(after.column == 1 && after.columnSpan == 2)
        #expect(after.horizontalBounds(in: 300).width == 198)
    }

    @Test func spansAreRecomputedAfterOrderingScheduledLanes() {
        let result = DayLayout.layered([
            item("later-lane", (9, 0), (11, 0)), item("earlier-lane", (9, 15), (10, 0)),
            item("last", (10, 0), (10, 30)),
        ], declined: [], lanes: ["earlier-lane": 0, "later-lane": 1, "last": 0], day: day, calendar: calendar)
        #expect(result.map(\.column) == [1, 0, 0])
        #expect(result.map(\.columnSpan) == [1, 1, 1])
    }

    @Test func cascadeKeepsEarlierCardsTouchableAfterLaneReorderingAndReuse() {
        let result = DayLayout.layered([
            item("background", (9, 0), (12, 0)), item("first", (9, 15), (10, 0)),
            item("middle", (9, 30), (10, 30)), item("later", (10, 0), (11, 0)),
        ], declined: [], lanes: ["first": 0, "background": 1, "middle": 2, "later": 0], day: day, calendar: calendar)
        #expect(result.map(\.column) == [1, 0, 2, 0])
        let bounds = result.map { $0.horizontalBounds(in: 120, minimumWidth: 44) }
        #expect(bounds.allSatisfy { $0.width >= 44 })
        #expect(zip(bounds, bounds.dropFirst()).allSatisfy { $1.x - $0.x >= 12 })
    }

    @Test func declinedInvitesLeaveTheTaskInThePrimaryLane() throws {
        let items = [
            item("declined-a", (9, 0), (10, 0)),
            item("declined-b", (9, 15), (10, 0)),
            item("task", (9, 15), (10, 0)),
            item("later", (10, 0), (11, 0)),
        ]
        let result = DayLayout.layered(items, declined: ["declined-a", "declined-b"], lanes: ["task": 0],
                                       day: day, calendar: calendar)
        let task = try #require(result.first { $0.id == "task" })
        let invite = try #require(result.first { $0.id == "declined-a" })
        #expect(task.column == 0 && task.columnCount == 1)
        #expect(task.widthFraction > 0.75 && task.widthFraction == invite.leadingFraction)
        #expect(invite.columnCount == 2)
        #expect(result.last?.widthFraction == 1)
        let primaryBounds = task.horizontalBounds(in: 120, minimumWidth: 44)
        let inviteBounds = invite.horizontalBounds(in: 120)
        #expect(primaryBounds.width >= 44 && primaryBounds.x + primaryBounds.width < inviteBounds.x)
        #expect(inviteBounds.width < 44 && !inviteBounds.cascades)
    }

    @Test func decliningAndAcceptingRestoresOrdinaryCollisionLayout() {
        let items = [item("task", (9, 0), (10, 0)), item("invite", (9, 0), (10, 0))]
        let accepted = DayLayout.layered(items, declined: [], lanes: [:], day: day, calendar: calendar)
        #expect(accepted == DayLayout.layout(items, day: day, calendar: calendar))
        let declined = DayLayout.layered(items, declined: ["invite"], lanes: [:], day: day, calendar: calendar)
        #expect(declined.allSatisfy { $0.columnCount == 1 })
    }

    @Test func chainedOverlapsShareAClusterAndReuseColumns() {
        // A(9–10:30), B(10–11), C(10:45–12): A and C never overlap but are linked through B.
        let result = frames([item("a", (9, 0), (10, 30)), item("b", (10, 0), (11, 0)), item("c", (10, 45), (12, 0))])
        #expect(result["a"]?.column == 0)
        #expect(result["b"]?.column == 1)
        #expect(result["c"]?.column == 0)
        #expect(result.values.allSatisfy { $0.columnCount == 2 })
    }

    @Test func separateClustersDoNotAffectEachOther() {
        let result = frames([
            item("a", (9, 0), (10, 0)), item("b", (9, 0), (10, 0)), item("c", (9, 0), (10, 0)),
            item("d", (13, 0), (14, 0)),
        ])
        #expect(Set([result["a"]!.column, result["b"]!.column, result["c"]!.column]) == [0, 1, 2])
        #expect(result["a"]?.columnCount == 3)
        #expect(result["d"]?.column == 0)
        #expect(result["d"]?.columnCount == 1)
    }

    @Test func sameStartPutsLongerItemFirst() {
        let result = frames([item("short", (9, 0), (9, 30)), item("long", (9, 0), (11, 0))])
        #expect(result["long"]?.column == 0)
        #expect(result["short"]?.column == 1)
        let ordered = DayLayout.layout([item("short", (9, 0), (9, 30)), item("long", (9, 0), (11, 0))], day: day, calendar: calendar)
        #expect(ordered.map(\.id) == ["long", "short"])
    }

    @Test func outputIsInDrawingOrder() {
        let ordered = DayLayout.layout([item("late", (15, 0), (16, 0)), item("early", (8, 0), (9, 0))], day: day, calendar: calendar)
        #expect(ordered.map(\.id) == ["early", "late"])
    }

    @Test func itemCrossingMidnightIsClampedOnBothDays() {
        // Tue Nov 3 22:00 → Wed Nov 4 02:00.
        let overnight = item("night", (22, 0), (2, 0), dayOffset: -1, endDayOffset: 0)
        let onWednesday = frames([overnight])
        #expect(onWednesday["night"]?.startMinute == 0)
        #expect(onWednesday["night"]?.endMinute == 120)
        let onTuesday = frames([overnight], day: PacificTestCalendar.date(2026, 11, 3))
        #expect(onTuesday["night"]?.startMinute == 1320)
        #expect(onTuesday["night"]?.endMinute == 1440)

        // A multi-day item fills the whole day.
        let multiDay = LayoutItem(id: "multi", start: PacificTestCalendar.date(2026, 11, 2, 12), end: PacificTestCalendar.date(2026, 11, 6, 12))
        let result = frames([multiDay])
        #expect(result["multi"]?.startMinute == 0)
        #expect(result["multi"]?.endMinute == 1440)
    }

    @Test func itemsOutsideTheDayAreDropped() {
        let result = frames([
            item("yesterday", (9, 0), (10, 0), dayOffset: -1),
            item("tomorrow", (9, 0), (10, 0), dayOffset: 1),
            // Ends exactly at midnight at the start of the day: not part of it.
            item("endsAtMidnight", (23, 0), (0, 0), dayOffset: -1, endDayOffset: 0),
            // Starts exactly at midnight at the end of the day: not part of it either.
            item("startsAtNextMidnight", (0, 0), (1, 0), dayOffset: 1),
            item("kept", (9, 0), (10, 0)),
        ])
        #expect(result.keys.sorted() == ["kept"])
    }

    @Test func shortItemsAreTreatedAsMinimumLength() {
        // A 5-minute item at 9:00 occupies 9:00–9:15 and therefore overlaps 9:10–9:30.
        let result = frames([item("tiny", (9, 0), (9, 5)), item("next", (9, 10), (9, 30))])
        #expect(result["tiny"]?.startMinute == 540)
        #expect(result["tiny"]?.endMinute == 555)
        #expect(result["tiny"]?.durationMinutes == 15)
        #expect(result["tiny"]?.column == 0)
        #expect(result["next"]?.column == 1)
        #expect(result.values.allSatisfy { $0.columnCount == 2 })

        // With the minimum disabled, the same pair does not overlap.
        let raw = frames([item("tiny", (9, 0), (9, 5)), item("next", (9, 10), (9, 30))], minimumMinutes: 0)
        #expect(raw["tiny"]?.endMinute == 545)
        #expect(raw.values.allSatisfy { $0.columnCount == 1 })

        // A zero-length item is still drawn.
        let zero = frames([item("zero", (9, 0), (9, 0))])
        #expect(zero["zero"]?.startMinute == 540)
        #expect(zero["zero"]?.endMinute == 555)
    }

    @Test func minimumLengthNearMidnightShiftsStartUp() {
        let result = frames([item("late", (23, 55), (23, 58))])
        #expect(result["late"]?.startMinute == 1425)
        #expect(result["late"]?.endMinute == 1440)
    }

    @Test func minutesAreWallClockOnDSTDay() {
        // Sunday 2026-11-01: clocks fall back at 02:00, so 09:00 is 10 elapsed hours after midnight
        // but must still sit on the 9:00 line.
        let dst = PacificTestCalendar.date(2026, 11, 1)
        let nine = PacificTestCalendar.date(2026, 11, 1, 9)
        #expect(nine.timeIntervalSince(dst) == 10 * 3600)
        let result = frames([LayoutItem(id: "meeting", start: nine, end: PacificTestCalendar.date(2026, 11, 1, 10))], day: dst)
        #expect(result["meeting"]?.startMinute == 540)
        #expect(result["meeting"]?.endMinute == 600)
    }

    @Test func dayParameterIsNormalizedToMidnight() {
        let result = frames([item("a", (9, 0), (10, 0))], day: PacificTestCalendar.date(2026, 11, 4, 17, 45))
        #expect(result["a"]?.startMinute == 540)
    }

    @Test func worksWithNonStringIdentifiers() {
        let items = [LayoutItem(id: 1, start: PacificTestCalendar.date(2026, 11, 4, 9), end: PacificTestCalendar.date(2026, 11, 4, 10))]
        let result = DayLayout.layout(items, day: day, calendar: calendar)
        #expect(result.first?.id == 1)
    }
}
