import FloridaKit
import SwiftUI

struct AgendaMonthGrid: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .caption2) private var minimumRowHeight = 114.0
    @State private var snapshot: Snapshot?
    let showTasksOnCalendar: Bool
    let onSelectDay: (Date) -> Void
    let onSelectEvent: (CalendarEvent) -> Void
    let onEditTask: (TaskItem) -> Void

    var body: some View {
        let calendar = model.calendar
        let query = Query(
            range: DateNavigation.visibleRange(for: .month, anchor: model.selectedDay, calendar: calendar),
            calendar: calendar, includesTasks: showTasksOnCalendar)
        let weeks = MonthLayout.weeks(in: query.range, calendar: calendar)
        let chips = snapshot?.query == query ? snapshot?.days ?? [:] : [:]
        GeometryReader { geometry in
            let width = geometry.size.width / CGFloat(MonthLayout.daysPerWeek)
            let rowHeight = max(minimumRowHeight, (geometry.size.height - 25) / CGFloat(MonthLayout.weekCount))
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(weeks.first ?? [], id: \.self) { day in
                        Text(day.formatted(dateFormat(.dateTime.weekday(.abbreviated))))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: width)
                    }
                }
                .frame(height: 24)
                .accessibilityHidden(true)
                Divider()
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(weeks, id: \.first) { week in
                            HStack(spacing: 0) {
                                ForEach(week, id: \.self) { day in
                                    cell(day, chips: chips[day] ?? DayChips())
                                        .frame(width: width, height: rowHeight, alignment: .topLeading)
                                        .overlay(alignment: .trailing) { Divider() }
                                }
                            }
                            Divider()
                        }
                    }
                }
                .id(query.range)
                .accessibilityIdentifier("agenda-month-grid")
            }
        }
        .task(id: query) {
            guard let database = model.database else { return }
            do {
                for try await result in database.observeCalendarChips(
                    in: query.range, calendar: calendar, includeTasks: query.includesTasks
                ) {
                    guard !Task.isCancelled else { return }
                    snapshot = Snapshot(query: query, days: Self.group(result.events, tasks: result.tasks, query: query))
                }
            } catch where !Task.isCancelled {
                model.lastError = "Could not read the month: \(error.localizedDescription)"
            } catch {}
        }
    }

    private func cell(_ day: Date, chips: DayChips) -> some View {
        let isToday = day == model.today
        let inMonth = model.calendar.isDate(day, equalTo: model.selectedDay, toGranularity: .month)
        let number = model.calendar.component(.day, from: day)
        let packing = MonthLayout.Packing(allDay: chips.allDay.count, timed: chips.timed.count)
        return ZStack(alignment: .topLeading) {
            Button { onSelectDay(day) } label: {
                Text(day.formatted(dateFormat(.dateTime.day())))
                    .font(.caption.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? FloridaStyle.paper : (inMonth ? FloridaStyle.ink : Color.secondary))
                    .frame(width: 22, height: 22)
                    .background(isToday ? FloridaStyle.ink : .clear, in: Circle())
                    .padding(.top, 3)
                    .padding(.leading, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(day.formatted(dateFormat(.dateTime.weekday(.wide).month(.wide).day().year())))
            .accessibilityValue(isToday ? "Today" : "")
            .accessibilityIdentifier(inMonth ? "month-day-\(number)" : "month-adjacent-day-\(number)")

            VStack(alignment: .leading, spacing: 2) {
                ForEach(chips.allDay.prefix(packing.allDay)) { chip($0) }
                ForEach(chips.timed.prefix(packing.timed)) { chip($0) }
                if packing.overflow > 0 {
                    Button { onSelectDay(day) } label: {
                        Text("+\(packing.overflow) more")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Day view")
                }
            }
            .padding(.horizontal, 3)
            .padding(.top, 27)
        }
        .background(inMonth ? .clear : Color.primary.opacity(0.025))
    }

    @ViewBuilder private func chip(_ item: Chip) -> some View {
        switch item {
        case .event(let event):
            let timing = event.allDay ? nil : event.startAt.map { $0.formatted(chipTimeFormat) }
            Button { onSelectEvent(event) } label: {
                chipLabel(title: AgendaItem.event(event).title, time: timing,
                          tint: model.eventStyle(event).fill, declined: event.isDeclined)
            }
            .buttonStyle(.plain)
            .accessibilityValue(event.isDeclined ? "Declined" : (timing ?? "All day"))
            .accessibilityIdentifier("month-event-\(event.id)")
        case .task(let block):
            Button { onEditTask(block.task) } label: {
                chipLabel(title: block.task.title, time: block.placement.startAt.formatted(chipTimeFormat),
                          tint: Color.category(model.category(id: block.task.categoryId)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("month-task-\(block.placement.id)")
        }
    }

    private func chipLabel(title: String, time: String?, tint: Color, declined: Bool = false) -> some View {
        HStack(spacing: 3) {
            if declined {
                Image(systemName: DeclinedInviteStyle.symbol)
                    .accessibilityHidden(true)
            } else {
                Circle().fill(tint).frame(width: 5, height: 5)
                    .accessibilityHidden(true)
            }
            Text(time.map { "\($0) \(title)" } ?? title)
                .lineLimit(1)
        }
        .font(.caption2)
        .foregroundStyle(declined ? DeclinedInviteStyle.ink : FloridaStyle.ink)
        .accessibilityLabel(time.map { "\($0), \(title)" } ?? title)
        .padding(.horizontal, 3)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(declined ? DeclinedInviteStyle.fillOpacity : 0.14),
                    in: RoundedRectangle(cornerRadius: 3))
        .declinedInviteOutline(declined, radius: 3)
        .contentShape(Rectangle())
    }

    private func dateFormat(_ style: Date.FormatStyle) -> Date.FormatStyle {
        var style = style
        style.calendar = model.calendar
        style.timeZone = model.calendar.timeZone
        return style
    }

    private var chipTimeFormat: Date.FormatStyle {
        dateFormat(.dateTime.hour(.defaultDigits(amPM: .narrow)).minute())
    }

    private struct Query: Hashable {
        let range: Range<Date>
        let calendar: Calendar
        let includesTasks: Bool
    }

    private struct Snapshot {
        let query: Query
        let days: [Date: DayChips]
    }

    private struct DayChips {
        var allDay: [Chip] = []
        var timed: [Chip] = []
    }

    private enum Chip: Identifiable {
        case event(CalendarEvent)
        case task(ScheduledBlock)

        var id: String {
            switch self {
            case .event(let event): "event-\(event.id)"
            case .task(let block): "task-\(block.placement.id)"
            }
        }

        var start: Date {
            switch self {
            case .event(let event): event.startAt ?? .distantPast
            case .task(let block): block.placement.startAt
            }
        }
    }

    private static func group(_ events: [CalendarEvent], tasks: [ScheduledBlock], query: Query) -> [Date: DayChips] {
        var days: [Date: DayChips] = [:]
        let items = (events.map(Chip.event) + tasks.map(Chip.task)).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        for item in items {
            let end: Date
            let allDay: Bool
            switch item {
            case .event(let event):
                guard let eventEnd = event.endAt else { continue }
                end = eventEnd
                allDay = event.allDay
            case .task(let block):
                end = block.placement.endAt
                allDay = false
            }
            for day in MonthLayout.coveredDays(
                start: item.start, end: end, allDay: allDay, in: query.range, calendar: query.calendar
            ) {
                if allDay {
                    days[day, default: DayChips()].allDay.append(item)
                } else {
                    days[day, default: DayChips()].timed.append(item)
                }
            }
        }
        return days
    }
}
