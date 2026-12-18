import FloridaKit
import SwiftUI

struct MenuBarMonthView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var hasKeyboard: Bool
    @State private var browsing: MiniMonth?
    @State private var hoveredDay: Date?
    @State private var dots: MonthDots?
    let openDay: (Date) -> Void

    private var month: MiniMonth {
        browsing ?? MiniMonth(selectedDay: model.selectedDay, calendar: model.calendar)
    }

    var body: some View {
        let month = month
        let database = model.database
        let query = EventQuery(range: month.range, database: database.map { ObjectIdentifier($0) })
        let today = month.calendar.startOfDay(for: model.clockNow)
        VStack(alignment: .leading, spacing: 8) {
            header(month.month)
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                weekdayHeader(calendar: month.calendar)
                ForEach(month.weeks, id: \.self) { week in
                    GridRow {
                        ForEach(week, id: \.self) { day in
                            let calendars = dots?.query == query ? dots?.days[day] ?? [] : []
                            dayCell(day, month: month, today: today, calendars: calendars)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: 264)
        .focusable()
        .focused($hasKeyboard)
        .focusEffectDisabled()
        .defaultFocus($hasKeyboard, true)
        .onKeyPress(phases: [.down, .repeat]) { handleKey($0) }
        .onChange(of: model.selectedDay) { _, _ in browsing = nil }
        .task(id: query) {
            guard let database else { return }
            do {
                for try await events in database.observeEvents(in: query.range, calendar: month.calendar) {
                    guard !Task.isCancelled else { return }
                    dots = MonthDots(query: query, days: month.eventCalendarsByDay(events))
                }
            } catch is CancellationError {
            } catch {
                DiagnosticsRecorder.shared.error("mac.menuBar", "observeEvents", error)
            }
        }
    }

    private func header(_ date: Date) -> some View {
        HStack(spacing: 4) {
            Text(DateText.monthTitle(date))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityIdentifier("menu-bar-month-title")
            Spacer(minLength: 2)
            Button("Today") { browse { $0.select(model.clockNow) } }
                .font(.caption)
                .padding(.trailing, 4)
            monthArrow(-1, title: "Previous month", symbol: "chevron.left")
            monthArrow(1, title: "Next month", symbol: "chevron.right")
        }
        .frame(height: 24)
        .buttonStyle(.borderless)
    }

    private func monthArrow(_ offset: Int, title: String, symbol: String) -> some View {
        Button {
            browse { $0.moveMonth(by: offset) }
        } label: {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .help(title)
    }

    private func weekdayHeader(calendar: Calendar) -> some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return GridRow {
            ForEach(0..<MonthLayout.daysPerWeek, id: \.self) { offset in
                let index = (calendar.firstWeekday - 1 + offset) % symbols.count
                Text(symbols[index])
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 31, height: 15)
                    .accessibilityHidden(true)
            }
        }
    }

    private func dayCell(_ day: Date, month: MiniMonth, today: Date, calendars: [String]) -> some View {
        let isToday = day == today
        let selected = day == month.selectedDay
        let inMonth = month.calendar.isDate(day, equalTo: month.month, toGranularity: .month)
        let outline = RoundedRectangle(cornerRadius: 6)
        return Button {
            activate(day)
        } label: {
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 12, weight: isToday || selected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.accentColor : (inMonth ? .primary : .secondary))
                HStack(spacing: 2) {
                    ForEach(calendars, id: \.self) { id in
                        Circle()
                            .fill(model.calendarsById[id]?.tint ?? Color.defaultCalendar)
                            .frame(width: 3, height: 3)
                    }
                }
                .frame(height: 3)
                .accessibilityHidden(true)
            }
            .frame(width: 31, height: 26)
            .background {
                outline.fill(isToday ? Color.accentColor.opacity(0.17) : .clear)
                if hoveredDay == day { outline.fill(Color.primary.opacity(0.08)) }
            }
            .overlay { if selected { outline.strokeBorder(Color.accentColor.opacity(0.75)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { inside in
            if inside { hoveredDay = day }
            else if hoveredDay == day { hoveredDay = nil }
        }
        .accessibilityLabel(DateText.longDay(day))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func browse(_ change: (inout MiniMonth) -> Void) {
        var next = month
        change(&next)
        browsing = next
        hasKeyboard = true
    }

    private func activate(_ day: Date) {
        browsing = nil
        openDay(day)
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard hasKeyboard, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch press.key {
        case .leftArrow, .rightArrow:
            let offset = press.key == .leftArrow ? -1 : 1
            if press.modifiers.contains(.shift) { browse { $0.moveMonth(by: offset) } }
            else { browse { $0.moveDay(by: offset) } }
        case .return where !press.modifiers.contains(.shift):
            if press.phase == .down { activate(month.selectedDay) }
        default:
            switch press.characters {
            case "[": browse { $0.moveMonth(by: -1) }
            case "]": browse { $0.moveMonth(by: 1) }
            default: return .ignored
            }
        }
        return .handled
    }

    private struct EventQuery: Equatable {
        let range: Range<Date>
        let database: ObjectIdentifier?
    }

    private struct MonthDots {
        let query: EventQuery
        let days: [Date: [String]]
    }
}
