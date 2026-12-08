import FloridaKit
import Foundation

/// One row of the day timeline: a calendar event, a scheduled task block, a plan block (a
/// commitment such as the gym, or time held for a project), a Catch up block, or the ghost of a
/// block finished today, with a common start and end so the kinds can be merged and sorted.
enum AgendaItem: Identifiable, Hashable {
    case event(CalendarEvent)
    case block(ScheduledBlock)
    case plan(PlanBlock)
    case catchUp(CatchUpBlock)
    case ghost(GhostBlock)

    var id: String {
        switch self {
        case .event(let event): "event-\(event.id)"
        case .block(let block): "block-\(block.placement.id)"
        case .plan(let block): "plan-\(block.id)"
        case .catchUp(let block): "catch-up-\(block.id)"
        case .ghost(let ghost): "ghost-\(ghost.id)"
        }
    }

    var start: Date {
        switch self {
        case .event(let event): event.startAt ?? .distantPast
        case .block(let block): block.placement.startAt
        case .plan(let block): block.startAt
        case .catchUp(let block): block.startAt
        case .ghost(let ghost): ghost.start
        }
    }

    var end: Date {
        switch self {
        case .event(let event): event.endAt ?? start
        case .block(let block): block.placement.endAt
        case .plan(let block): block.endAt
        case .catchUp(let block): block.endAt
        case .ghost(let ghost): ghost.end
        }
    }

    /// The lane of work that shares its time with other work (0–2); nil for everything else.
    var lane: Int? {
        switch self {
        case .block(let block): block.placement.lane
        case .plan(let block): block.lane
        case .event, .catchUp, .ghost: nil
        }
    }

    var title: String {
        switch self {
        case .event(let event):
            guard let summary = event.summary, !summary.isEmpty else { return "(No title)" }
            return summary
        case .block(let block):
            return block.task.title
        case .plan(let block):
            return block.title
        case .catchUp(let block):
            return block.laterDisplayTitle
        case .ghost(let ghost):
            return ghost.title
        }
    }

    func isInProgress(at now: Date) -> Bool {
        countsInTimeline && start <= now && now < end
    }

    var countsInTimeline: Bool {
        if case .event(let event) = self { return !event.isDeclined }
        return true
    }

    func isOver(at now: Date) -> Bool {
        end <= now
    }

    /// Timed events, task blocks, plan blocks, Catch up and ghosts of the day, by start then end. Work in
    /// lanes that starts together reads in lane order whatever its ends, as the day grid draws it.
    static func timed(from agenda: DayAgenda?, ghosts: [GhostBlock], catchUpBlocks: [CatchUpBlock]) -> [AgendaItem] {
        let events = (agenda?.events ?? []).filter { !$0.allDay }.map(AgendaItem.event)
        let blocks = (agenda?.placements ?? []).map(AgendaItem.block)
        let plan = (agenda?.planBlocks ?? []).map(AgendaItem.plan)
        let catchUp = catchUpBlocks.map(AgendaItem.catchUp)
        let completed = agenda?.completedTasks ?? []
        let completions = completed.compactMap(GhostBlock.completion)
        let completedIDs = Set(completed.map(\.id))
        let visibleGhosts = ghosts.filter { !completedIDs.contains($0.taskId) } + completions
        var items = events + blocks + plan + catchUp + visibleGhosts.map(AgendaItem.ghost)
        items.sort { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            if lhs.end != rhs.end { return lhs.end < rhs.end }
            return (lhs.lane ?? -1) < (rhs.lane ?? -1)
        }
        // The items with a lane then trade places among themselves into lane order. A second
        // pass, not a "lane before end" rule in the sort: that rule for laned pairs only
        // contradicts itself once an item without a lane starts with them and ends between them.
        let laned = items.indices.filter { items[$0].lane != nil }
        let inLaneOrder = laned.map { items[$0] }.sorted { lhs, rhs in
            (lhs.start, lhs.lane ?? 0, lhs.end) < (rhs.start, rhs.lane ?? 0, rhs.end)
        }
        for (index, item) in zip(laned, inLaneOrder) {
            items[index] = item
        }
        return items
    }

    /// All-day events of the day, in store order.
    static func allDay(from agenda: DayAgenda) -> [CalendarEvent] {
        agenda.events.filter(\.allDay)
    }
}

/// Open time between two timeline items. On today a gap already under way starts at `now`.
struct FreeGap: Identifiable, Hashable {
    var start: Date
    var end: Date

    var id: String { "gap-\(start.timeIntervalSinceReferenceDate)" }
    var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
}

/// The timeline list contents: items, free gaps between them, and the "now" marker before the
/// first row that has not started yet.
enum TimelineRow: Identifiable, Hashable {
    case item(AgendaItem)
    case gap(FreeGap)
    case now

    static let minimumGapMinutes = 15

    var id: String {
        switch self {
        case .item(let item): item.id
        case .gap(let gap): gap.id
        case .now: "now"
        }
    }

    /// `now` is nil on days other than today: no marker, and every gap counts.
    static func rows(for items: [AgendaItem], now: Date?, showsGaps: Bool, showsTasks: Bool = true) -> [TimelineRow] {
        var gaps: [FreeGap] = []
        if showsGaps {
            var busyUntil: Date?
            for item in items where item.countsInTimeline {
                if let busyUntil, let gap = gap(from: busyUntil, to: item.start, now: now) {
                    gaps.append(gap)
                }
                busyUntil = max(busyUntil ?? item.end, item.end)
            }
        }
        var remainingGaps = gaps[...]
        var rows: [TimelineRow] = []
        for item in items {
            while let gap = remainingGaps.first, gap.start <= item.start {
                rows.append(.gap(gap))
                remainingGaps = remainingGaps.dropFirst()
            }
            switch item {
            case .event, .plan, .catchUp: rows.append(.item(item))
            case .block, .ghost:
                if showsTasks { rows.append(.item(item)) }
            }
        }
        guard let now else { return rows }
        let index = rows.firstIndex { row in
            switch row {
            case .item(let item): item.start > now
            case .gap: true
            case .now: false
            }
        } ?? rows.endIndex
        rows.insert(.now, at: index)
        return rows
    }

    /// The gap from `start` to `end` when at least `minimumGapMinutes` of it is still ahead.
    static func gap(from start: Date, to end: Date, now: Date?) -> FreeGap? {
        let start = now.map { max(start, $0) } ?? start
        let gap = FreeGap(start: start, end: end)
        return gap.minutes >= minimumGapMinutes ? gap : nil
    }
}
