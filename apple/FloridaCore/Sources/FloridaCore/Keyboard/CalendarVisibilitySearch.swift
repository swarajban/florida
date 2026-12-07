import Foundation

public enum CalendarVisibilitySearch {
    public static func email(for calendar: CalendarInfo) -> String? {
        calendar.googleId.contains("@") ? calendar.googleId : nil
    }

    public static func actionTitle(for calendar: CalendarInfo) -> String {
        "\(calendar.selected ? "Hide" : "Show") calendar: \(calendar.summary)"
    }

    public static func score(_ query: String, for calendar: CalendarInfo, includingAction: Bool = false) -> Int? {
        let query = normalized(query)
        let fields = [calendar.summary, email(for: calendar), includingAction ? actionTitle(for: calendar) : nil]
        return fields.compactMap { $0 }.compactMap { FuzzyMatch.score(query, in: normalized($0)) }.max()
    }

    public static func ranked(_ calendars: [CalendarInfo], query: String) -> [CalendarInfo] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return calendars }
        return FuzzyMatch.ranked(calendars) { score(query, for: $0) }
    }

    public static func highlightedID(in ids: [String], keeping current: String?) -> String? {
        if let current, ids.contains(current) { return current }
        return ids.first
    }

    public static func moveHighlight(in ids: [String], from current: String?, down: Bool) -> String? {
        guard let current, let index = ids.firstIndex(of: current) else { return ids.first }
        return ids[min(ids.count - 1, max(0, index + (down ? 1 : -1)))]
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
