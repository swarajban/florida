import Foundation
import Testing
@testable import FloridaCore

struct CalendarVisibilitySearchTests {
    @Test func ranksNamesAndEmailsWithoutDroppingHiddenCalendars() {
        let calendars = [
            calendar("scattered", "Patricia"),
            calendar("substring", "Team Príya"),
            calendar("prefix", "Príya Shah", selected: false),
            calendar("another", "Príya Shah"),
            calendar("email", "Design", googleId: "priya.s@coworkers.example"),
            calendar("opaque", "Sales", googleId: "internal123"),
        ]

        #expect(CalendarVisibilitySearch.ranked(calendars, query: "  PRI ").map(\.id) ==
                ["prefix", "another", "email", "substring", "scattered"])
        #expect(CalendarVisibilitySearch.ranked(calendars, query: "pys@cowork").map(\.id) == ["email"])
        #expect(CalendarVisibilitySearch.ranked(calendars, query: "internal123").isEmpty)
        #expect(CalendarVisibilitySearch.ranked(calendars, query: " \n ") == calendars)
    }

    @Test func actionTitlesMatchTheirCurrentVisibility() {
        let visible = calendar("visible", "Priya")
        let hidden = calendar("hidden", "Priya", selected: false)
        #expect(CalendarVisibilitySearch.actionTitle(for: visible) == "Hide calendar: Priya")
        #expect(CalendarVisibilitySearch.actionTitle(for: hidden) == "Show calendar: Priya")
        #expect(CalendarVisibilitySearch.score("hide calendar", for: visible, includingAction: true) != nil)
        #expect(CalendarVisibilitySearch.score("hide calendar", for: hidden, includingAction: true) == nil)
        #expect(CalendarVisibilitySearch.score("hide calendar", for: visible) == nil)
    }

    @Test func highlightFollowsIdentityAndClampsToVisibleRows() {
        let ids = ["priya", "ana", "grace"]
        #expect(CalendarVisibilitySearch.highlightedID(in: ids, keeping: nil) == "priya")
        #expect(CalendarVisibilitySearch.highlightedID(in: ids, keeping: "grace") == "grace")
        #expect(CalendarVisibilitySearch.highlightedID(in: ["ana"], keeping: "grace") == "ana")
        #expect(CalendarVisibilitySearch.highlightedID(in: [], keeping: "priya") == nil)
        #expect(CalendarVisibilitySearch.moveHighlight(in: ids, from: "priya", down: true) == "ana")
        #expect(CalendarVisibilitySearch.moveHighlight(in: ids, from: "ana", down: false) == "priya")
        #expect(CalendarVisibilitySearch.moveHighlight(in: ids, from: "priya", down: false) == "priya")
        #expect(CalendarVisibilitySearch.moveHighlight(in: ids, from: "grace", down: true) == "grace")
        #expect(CalendarVisibilitySearch.moveHighlight(in: [], from: nil, down: true) == nil)
    }

    private func calendar(_ id: String, _ name: String, googleId: String = "", selected: Bool = true) -> CalendarInfo {
        CalendarInfo(id: id, accountId: "work", googleId: googleId, summary: name,
                     accessRole: "reader", selected: selected, updatedAt: .distantPast)
    }
}
