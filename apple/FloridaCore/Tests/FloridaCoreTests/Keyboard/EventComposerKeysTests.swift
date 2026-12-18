import Foundation
import Testing
@testable import FloridaCore

struct EventComposerKeysTests {
    @Test func shortcutTargetsAreUniqueAndNumbered() {
        let shortcuts = EventComposerKeys.shortcuts
        #expect(Set(shortcuts.map(\.chord)).count == shortcuts.count)
        #expect(Set(shortcuts.map(\.target)).count == shortcuts.count)
        #expect(shortcuts.prefix(7).map(\.target) == [.date, .time, .calendar, .recurrence, .location, .title, .guests])
        #expect(shortcuts.prefix(7).map(\.chord) == (1...7).map { KeyChord(String($0), [.command]) })
        #expect(shortcuts.first { $0.target == .add }?.chord == KeyChord("return", [.command]))
        #expect(shortcuts.first { $0.target == .cancel }?.chord == KeyChord("escape"))
    }

    @Test func traversalRespectsVisualOrderAndUnavailableControls() {
        let order = EventComposerKeys.focusOrder(event: true, link: false, reset: true,
            guestEmails: ["a@example.com"], canAddGuest: true, canOpenDetails: true, canSave: true)
        #expect(order == [.input, .title, .date, .time, .recurrence, .location, .reset,
            .guestRemove("a@example.com"), .guests, .guestAdd, .calendar, .details, .add, .cancel])
        #expect(EventComposerKeys.step(from: .input, in: order, backwards: true, wrapping: true) == .cancel)
        #expect(EventComposerKeys.step(from: .cancel, in: order, backwards: false, wrapping: true) == .input)
        #expect(EventComposerKeys.step(from: .details, in: order, backwards: true, wrapping: true) == .calendar)
        #expect(EventComposerKeys.focusOrder(event: false, link: true, reset: false, guestEmails: [],
            canAddGuest: false, canOpenDetails: false, canSave: true) == [.input, .linkDestination, .add, .cancel])
        #expect(EventComposerKeys.editorOrder(for: .time, allDay: true) == [.allDay, .done])
        let date = EventComposerKeys.editorOrder(for: .date)
        #expect(date == [.editText, .month, .done])
        #expect(EventComposerKeys.step(from: .done, in: date, backwards: false, wrapping: false) == nil)
    }

    @Test func typedTimeUsesEventDayAndPreservesDurationWithoutAnEnd() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 9)))
        let afternoon = try #require(EventQuickAddParser.editedTime("3pm", on: start, duration: 2700, calendar: calendar))
        #expect(calendar.isDate(afternoon.start, inSameDayAs: start))
        #expect(calendar.component(.hour, from: afternoon.start) == 15)
        #expect(afternoon.duration == 2700)
        let range = try #require(EventQuickAddParser.editedTime("3-4:30", on: start, duration: 2700, calendar: calendar))
        #expect(range.duration == 5400)
        let overnight = try #require(EventQuickAddParser.editedTime("11pm–1am", on: start, duration: 2700, calendar: calendar))
        #expect(overnight.duration == 7200)
        #expect(calendar.component(.day, from: overnight.end) == 27)
        #expect(EventQuickAddParser.editedTime("tomorrow 3pm", on: start, duration: 2700, calendar: calendar) == nil)
    }
}
