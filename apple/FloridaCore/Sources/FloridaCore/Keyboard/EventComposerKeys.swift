public enum EventComposerKeys {
    public enum Focus: Hashable, Sendable {
        case input, linkDestination, title, date, time, recurrence, location, reset
        case guests, guestAdd, guestRemove(String)
        case calendar, details, add, cancel
        case editText, month, allDay, interval, limit, count, done
    }

    public struct Shortcut: Sendable {
        public let target: Focus
        public let label: String
        public let chord: KeyChord

        fileprivate init(_ target: Focus, _ label: String, _ key: String, command: Bool = true) {
            self.target = target
            self.label = label
            chord = KeyChord(key, command ? [.command] : [])
        }
    }

    public static let shortcuts: [Shortcut] = [
        .init(.date, "Date", "1"), .init(.time, "Time", "2"), .init(.calendar, "Saving to", "3"),
        .init(.recurrence, "Repeat", "4"), .init(.location, "Location", "5"), .init(.title, "Title", "6"),
        .init(.guests, "Guests", "7"), .init(.details, "Details", "e"), .init(.add, "Save", "return"),
        .init(.cancel, "Close editor / cancel", "escape", command: false),
    ]

    public static func focusOrder(
        event: Bool, link: Bool, reset: Bool, guestEmails: [String], canAddGuest: Bool,
        canOpenDetails: Bool, canSave: Bool
    ) -> [Focus] {
        var order: [Focus] = [.input]
        if link { order.append(.linkDestination) }
        if event {
            order += [.title, .date, .time, .recurrence, .location]
            if reset { order.append(.reset) }
            order += guestEmails.map(Focus.guestRemove)
            order.append(.guests)
            if canAddGuest { order.append(.guestAdd) }
            order.append(.calendar)
            if canOpenDetails { order.append(.details) }
        }
        if canSave { order.append(.add) }
        return order + [.cancel]
    }

    public static func editorOrder(
        for anchor: Focus, allDay: Bool = false, repeats: Bool = false, limited: Bool = false
    ) -> [Focus] {
        switch anchor {
        case .date: [.editText, .month, .done]
        case .time: allDay ? [.allDay, .done] : [.editText, .allDay, .done]
        case .recurrence: [.editText] + (repeats ? [.interval, .limit] + (limited ? [.count] : []) : []) + [.done]
        case .calendar, .title, .location: [.editText, .done]
        default: []
        }
    }

    public static func step(from focus: Focus?, in order: [Focus], backwards: Bool, wrapping: Bool) -> Focus? {
        guard !order.isEmpty else { return nil }
        guard let focus, let index = order.firstIndex(of: focus) else { return backwards ? order.last : order.first }
        let next = index + (backwards ? -1 : 1)
        if order.indices.contains(next) { return order[next] }
        return wrapping ? (backwards ? order.last : order.first) : nil
    }
}
