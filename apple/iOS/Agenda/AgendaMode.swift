import FloridaKit

extension AgendaMode {
    static let storageKey = "agenda.mode"

    /// Columns the time grid shows.
    var dayCount: Int? {
        switch self {
        case .list, .month: nil
        case .day: 1
        case .threeDays: 3
        }
    }

    var title: String {
        switch self {
        case .list: "List"
        case .day: "Day"
        case .threeDays: "3 Days"
        case .month: "Month"
        }
    }

    var symbolName: String {
        switch self {
        case .list: "list.bullet"
        case .day: "rectangle.portrait"
        case .threeDays: "rectangle.split.3x1"
        case .month: "calendar"
        }
    }
}
