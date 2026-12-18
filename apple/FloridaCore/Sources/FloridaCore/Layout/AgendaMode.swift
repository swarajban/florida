public enum AgendaMode: String, CaseIterable, Identifiable, Sendable {
    case list, day, threeDays, month

    public static let minimumMonthWidth = 550.0

    public var id: Self { self }

    public static func available(atWidth width: Double) -> [Self] {
        width >= minimumMonthWidth ? allCases : [.list, .day, .threeDays]
    }

    public func displayed(atWidth width: Double) -> Self {
        self == .month && width < Self.minimumMonthWidth ? .threeDays : self
    }
}
