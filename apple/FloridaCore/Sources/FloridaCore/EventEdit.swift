import Foundation

public struct EventEdit: Sendable {
    public enum Field: String, Codable, CaseIterable, Sendable {
        case summary, location, description, timing, attendees
    }

    public enum Action: String, Sendable {
        case saving = "Saving"
        case moving = "Moving"
        case deleting = "Deleting"
    }

    public static let rsvpNotice = "Your RSVP is sent to the organizer."

    public let fields: [Field]
    public let draft: CalendarEvent
    public let attendees: [EventAttendeeWrite]?

    public init(original: CalendarEvent, draft: CalendarEvent, attendees: [EventAttendeeWrite]? = nil) {
        self.draft = draft
        self.attendees = attendees
        fields = Field.allCases.filter { field in
            if field == .attendees {
                guard let attendees else { return false }
                let before = original.attendees ?? []
                return Set(before) != Set(EventAttendeeWrite.merging(attendees, into: before))
            }
            return !Self.matches(original, draft, field: field)
        }
    }

    public static func cleanedDraft(_ draft: CalendarEvent, original: CalendarEvent?) -> CalendarEvent {
        var draft = draft
        for field in [\CalendarEvent.summary, \.location, \.description] {
            guard original == nil || draft[keyPath: field] != original?[keyPath: field] else { continue }
            let text = draft[keyPath: field]?.trimmingCharacters(in: .whitespacesAndNewlines)
            draft[keyPath: field] = text?.isEmpty == true ? nil : text
        }
        return draft
    }

    public func seriesRestriction(from original: CalendarEvent, calendar: Calendar) -> String? {
        guard fields.contains(.timing) else { return nil }
        if original.allDay || draft.allDay {
            return "All-day date or type changes can only apply to this event."
        }
        if let start = original.startAt, let target = draft.startAt, calendar.isDate(start, inSameDayAs: target) {
            return nil
        }
        return "All Events keeps each event on its own day. Date changes can only apply to this event."
    }

    public func notification(for original: CalendarEvent, action: Action = .saving) -> String? {
        guard !fields.isEmpty else {
            guard draft.responseStatus != nil, original.responseStatus != draft.responseStatus else { return nil }
            return Self.rsvpNotification(for: original)
        }
        return Self.notification(for: original, action: action, attendees: fields.contains(.attendees) ? attendees : nil)
    }

    public static func rsvpNotification(for event: CalendarEvent) -> String? {
        isOrganizer(event) ? nil : rsvpNotice
    }

    public static func seriesNotification(for event: CalendarEvent) -> String? {
        isOrganizer(event) ? "All Events sends updates to any guests on the series." : nil
    }

    private static func isOrganizer(_ event: CalendarEvent) -> Bool {
        event.organizer?.isSelf ?? (event.attendees ?? []).contains { $0.organizer && $0.isSelf }
    }

    public static func notification(
        for event: CalendarEvent, action: Action, attendees: [EventAttendeeWrite]? = nil
    ) -> String? {
        let existing = event.attendees ?? []
        guard isOrganizer(event) || event.googleId.isEmpty else { return nil }
        let organizer = event.organizer?.email.lowercased()
        let ownEmails = Set(existing.filter { $0.isSelf || $0.organizer }.map { $0.email.lowercased() })
        let recipients = Set(existing.filter { !$0.organizer && !$0.isSelf }.map { $0.email.lowercased() })
            .union((attendees ?? []).map { $0.email.lowercased() })
            .subtracting(ownEmails)
            .filter { $0 != organizer }
        guard !recipients.isEmpty else { return nil }
        return "\(action.rawValue) sends updates to \(recipients.count) \(recipients.count == 1 ? "guest" : "guests")."
    }

    public func applyingToSeriesMember(_ member: CalendarEvent, relativeTo anchor: CalendarEvent) -> CalendarEvent {
        var source = draft
        let getsTiming = !member.allDay && member.startAt != nil
        if getsTiming, fields.contains(.timing), member.id != anchor.id,
           let start = draft.startAt, let end = draft.endAt, let anchorStart = anchor.startAt, let memberStart = member.startAt,
           !member.allDay {
            source.startAt = memberStart.addingTimeInterval(start.timeIntervalSince(anchorStart))
            source.endAt = source.startAt?.addingTimeInterval(end.timeIntervalSince(start))
        }
        if fields.contains(.attendees), let attendees {
            source.attendees = EventAttendeeWrite.merging(attendees, into: member.attendees ?? [])
        }
        return Self.copy(fields: getsTiming ? fields : fields.filter { $0 != .timing }, from: source, to: member)
    }

    public static func copy(fields: [Field], from source: CalendarEvent, to target: CalendarEvent) -> CalendarEvent {
        var result = target
        for field in fields {
            switch field {
            case .summary: result.summary = source.summary
            case .location: result.location = source.location
            case .description: result.description = source.description
            case .timing:
                result.startAt = source.startAt
                result.endAt = source.endAt
                result.allDay = source.allDay
            case .attendees:
                let responses = Dictionary((target.attendees ?? []).map { ($0.email.lowercased(), $0.responseStatus) },
                                           uniquingKeysWith: { first, _ in first })
                result.attendees = source.attendees?.map { attendee in
                    var attendee = attendee
                    attendee.responseStatus = responses[attendee.email.lowercased()] ?? attendee.responseStatus
                    return attendee
                }
            }
        }
        return result
    }

    public static func matches(_ a: CalendarEvent, _ b: CalendarEvent, fields: [Field]) -> Bool {
        fields.allSatisfy { matches(a, b, field: $0) }
    }

    private static func matches(_ a: CalendarEvent, _ b: CalendarEvent, field: Field) -> Bool {
        switch field {
        case .summary: (a.summary ?? "") == (b.summary ?? "")
        case .location: a.location == b.location
        case .description: a.description == b.description
        case .timing:
            a.allDay == b.allDay && equalTime(a.startAt, b.startAt) && equalTime(a.endAt, b.endAt)
        case .attendees: guestWrites(a) == guestWrites(b)
        }
    }

    public static func guestWrites(_ event: CalendarEvent) -> Set<EventAttendeeWrite> {
        Set(EventAttendeeWrite.normalized((event.attendees ?? []).filter { !$0.isSelf && !$0.organizer }.map {
            EventAttendeeWrite(email: $0.email, displayName: $0.displayName, optional: $0.optional)
        }))
    }

    private static func equalTime(_ a: Date?, _ b: Date?) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case (let a?, let b?): abs(a.timeIntervalSince(b)) < 0.001
        default: false
        }
    }
}
