import Foundation
import Testing
@testable import FloridaCore

struct EventEditTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private var original: CalendarEvent {
        CalendarEvent(id: "one", calendarId: "c", googleId: "g", summary: "Weekly",
                      startAt: date, endAt: date.addingTimeInterval(1_800), attendees: [
                        EventAttendee(email: "owner@example.com", organizer: true, isSelf: true),
                        EventAttendee(email: "guest@example.com", responseStatus: "accepted")
                      ], organizer: EventOrganizer(email: "owner@example.com", isSelf: true),
                      recurringEventId: "series", updatedAt: date)
    }

    @Test func noticesMatchChangedFieldsAndRecipients() {
        var edited = original
        edited.updatedAt.addTimeInterval(60)
        edited.blocksDay = true
        #expect(EventEdit(original: original, draft: edited).notification(for: original) == nil)
        edited.location = "Elsewhere"
        let move = EventEdit(original: original, draft: edited)
        #expect(move.fields == [.location])
        #expect(move.notification(for: original) == "Saving sends updates to 1 guest.")
        let guests = EventEdit(original: original, draft: edited, attendees: [.init(email: "new@example.com")])
        #expect(guests.notification(for: original) == "Saving sends updates to 2 guests.")
        #expect(EventEdit.notification(for: original, action: .deleting) == "Deleting sends updates to 1 guest.")
        var invited = original
        invited.organizer?.isSelf = false
        #expect(guests.notification(for: invited) == nil)
        #expect(EventEdit.seriesNotification(for: invited) == nil)
        var noGuests = original
        noGuests.attendees = []
        #expect(EventEdit.notification(for: noGuests, action: .moving) == nil)
        #expect(EventEdit.seriesNotification(for: noGuests) == "All Events sends updates to any guests on the series.")
        edited = invited
        edited.responseStatus = "accepted"
        #expect(EventEdit(original: invited, draft: edited).notification(for: invited) == EventEdit.rsvpNotice)
    }

    @Test func unchangedGuestsAndUncommittedEmail() {
        var entry = EventGuestEntry(attendees: original.attendees ?? [])
        #expect(entry.previewWrite(isNew: false) == nil)
        entry.input = "another@example.com"
        let edit = EventEdit(original: original, draft: original, attendees: entry.previewWrite(isNew: false))
        #expect(edit.fields == [.attendees])
        #expect(edit.notification(for: original) == "Saving sends updates to 2 guests.")
        #expect(entry.input == "another@example.com")
    }

    @Test func seriesEditMapsOnlySelectedFieldsAndKeepsEachDay() {
        var member = original
        member.id = "two"
        member.startAt = date.addingTimeInterval(7 * 86_400)
        member.endAt = member.startAt?.addingTimeInterval(1_800)
        member.location = "Exception"
        var edited = original
        edited.summary = "New"
        edited.startAt = date.addingTimeInterval(900)
        edited.endAt = date.addingTimeInterval(4_500)
        let edit = EventEdit(original: original, draft: edited)
        let changed = edit.applyingToSeriesMember(member, relativeTo: original)
        #expect(changed.summary == "New")
        #expect(changed.location == "Exception")
        #expect(changed.startAt == member.startAt?.addingTimeInterval(900))
        #expect(changed.endAt == changed.startAt?.addingTimeInterval(3_600))
        edited.allDay = true
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        #expect(EventEdit(original: original, draft: edited).seriesRestriction(from: original, calendar: calendar) != nil)
    }
}
