import Foundation

public struct LaterPresentation {
    private let library: [LaterItem]
    public let queue: [LaterItem]
    public let read: [LaterItem]
    public let archived: [LaterItem]

    public init(items: [LaterItem]) {
        library = items.filter { $0.deletedAt == nil }
        let groups = Dictionary(grouping: library, by: \.status)
        queue = groups[.queue, default: []]
        read = groups[.read, default: []]
        archived = groups[.archived, default: []]
    }

    public var labels: [String] {
        var seen: Set<String> = []
        return library.lazy.flatMap(\.labels)
            .filter { seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func items(in status: LaterItem.Status, label: String?, favoritesOnly: Bool, query: String = "") -> [LaterItem] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard label != nil || favoritesOnly || !search.isEmpty else { return items(in: status) }
        let key = label?.lowercased()
        return library.filter { item in
            if favoritesOnly && !item.isFavorite { return false }
            if let key, !item.labels.contains(where: { $0.lowercased() == key }) { return false }
            return search.isEmpty || item.title.localizedCaseInsensitiveContains(search)
                || item.labels.contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    public func items(in status: LaterItem.Status) -> [LaterItem] {
        switch status {
        case .queue: queue
        case .read: read
        case .archived: archived
        }
    }

    public func archivedThisMonth(at now: Date, calendar: Calendar) -> String {
        let count = archived.count { item in
            item.archivedAt.map { calendar.isDate($0, equalTo: now, toGranularity: .month) } ?? false
        }
        return "\(count) archived this month"
    }

    public func items(in block: CatchUpBlock) -> [LaterItem] {
        let unread = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
        return block.items.compactMap { scheduled in
            guard var item = unread[scheduled.id] else { return nil }
            item.estMinutes = item.estMinutes ?? scheduled.estMinutes
            return item
        }
    }
}

extension LaterItem.Status {
    public var laterDisplayTitle: String { rawValue.capitalized }
}

extension LaterItem {
    public var laterEstimateLabel: String { estMinutes.map { "\($0) min" } ?? "No estimate yet" }

    public func readingStatus(position: Int?, percent: Int?, filtered: Bool) -> String {
        guard kind == .article else { return filtered ? status.laterDisplayTitle : "" }
        if status == .read { return "Read" }
        let prefix = status == .archived ? "Archived · " : ""
        guard position != nil else { return prefix + "Unread" }
        guard let percent, percent > 0 else { return prefix + "Started" }
        return prefix + "Started · \(percent)%"
    }
}

extension CatchUpBlock {
    public var laterDisplayTitle: String { "Catch up · \(items.count)" }
}

public struct LaterVisit {
    private var openedUnreadID: String?

    public init() {}

    public mutating func open(_ item: LaterItem) {
        openedUnreadID = item.status == .queue ? item.id : nil
    }

    public mutating func finish(in later: LaterPresentation) -> LaterItem? {
        defer { openedUnreadID = nil }
        return later.queue.first { $0.id == openedUnreadID }
    }
}
