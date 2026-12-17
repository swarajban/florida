import FloridaKit
import SwiftUI

/// Six weeks of day cells listing each day's items as text lines. Click a day to highlight it,
/// click a line to select that item (double-click: edit a task, open an event's details),
/// double-click a day to open it in the day view.
struct MonthGridView: View {
    @Environment(AppModel.self) private var model

    static let maxLinesPerCell = 4

    var body: some View {
        let layout = model.gridLayout
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(layout.days.prefix(MonthLayout.daysPerWeek)), id: \.self) { day in
                    Text(day.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 4)
            Divider()
            ForEach(0..<MonthLayout.weekCount, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<MonthLayout.daysPerWeek, id: \.self) { weekday in
                        let index = week * MonthLayout.daysPerWeek + weekday
                        if layout.days.indices.contains(index) {
                            MonthCellView(dayIndex: index, layout: layout)
                        } else {
                            Color.clear
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                Divider()
            }
        }
    }
}

/// One day of the month grid.
struct MonthCellView: View {
    @Environment(AppModel.self) private var model
    let dayIndex: Int
    let layout: GridLayout

    var body: some View {
        let day = layout.days[dayIndex]
        let calendar = model.calendar
        let isToday = calendar.isDateInToday(day)
        let isSelectedDay = calendar.isDate(day, inSameDayAs: model.selectedDay)
        let inMonth = calendar.isDate(day, equalTo: model.anchorDate, toGranularity: .month)
        let allDay = layout.allDayByDay[dayIndex]
        let timed = layout.blocksByDay[dayIndex]
        let protected = AllDayBlocking.events(on: day, from: model.blockingAllDayEvents, calendar: calendar)
        let packing = MonthLayout.Packing(
            allDay: allDay.count, timed: timed.count, reserved: protected.count, limit: MonthGridView.maxLinesPerCell)

        VStack(alignment: .leading, spacing: 2) {
            Text(day.formatted(.dateTime.day()))
                .font(.caption.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? FloridaStyle.paper : (inMonth ? FloridaStyle.ink : Color.secondary))
                .frame(width: 20, height: 20)
                .background(isToday ? FloridaStyle.ink : .clear, in: Circle())
            DayBlockingHeader(day: day)
            ForEach(allDay.prefix(packing.allDay)) { block in
                line(item: block.item, day: day, text: block.title, tint: block.tint, filled: true, declined: block.isDeclined)
            }
            ForEach(timed.prefix(packing.timed)) { block in
                if case .catchUp(let id) = block.item,
                   let data = model.planSummary.catchUpBlocks.first(where: { $0.id == id }) {
                    catchUpLine(block, data: data, day: day)
                } else {
                    line(
                        item: block.item, day: day, text: "\(DateText.time(block.start)) \(block.title)",
                        tint: block.tint, filled: block.isEvent, completed: block.kind == .completed, declined: block.isDeclined)
                }
            }
            if packing.overflow > 0 {
                Text("+\(packing.overflow) more")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isSelectedDay ? FloridaStyle.ink.opacity(0.05) : (inMonth ? Color.clear : Color.primary.opacity(0.02)))
        .overlay(alignment: .trailing) {
            Divider()
        }
        .eventDetailPopover(
            model, eventId: model.eventDetailIndicatorDay == day ? model.eventDetailID : nil,
            indicatorDay: day)
        .contentShape(Rectangle())
        .onClick { isDouble in
            if isDouble {
                model.goTo(day: day)
                model.setViewMode(.day)
                return
            }
            model.focus = .calendar
            model.selectDay(day)
            // The status bar's note was about the line this click deselects.
            model.statusMessage = nil
            model.select(nil)
        }
    }

    private func catchUpLine(_ block: GridLayout.Block, data: CatchUpBlock, day: Date) -> some View {
        Button {
            guard model.availabilityShare == nil else { return }
            if model.jumpLabel(for: block.item) != nil {
                model.selectJumped(block.item)
            } else {
                model.select(block.item, in: .calendar)
                model.editSelection()
            }
        } label: {
            HStack(spacing: 4) {
                if let label = model.jumpLabel(for: block.item) {
                    JumpBadge(label: label)
                } else {
                    Image(systemName: "bookmark")
                        .font(.system(size: 8))
                        .foregroundStyle(block.tint)
                }
                Text(block.title)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(
                model.selection == block.item ? FloridaStyle.ink.opacity(0.12) : block.tint.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .catchUpBlockAccessibility(itemCount: data.items.count)
        .catchUpPopover(model, id: layout.day(of: block.item) == day ? data.id : nil)
    }

    private func line(item: ItemID, day: Date, text: String, tint: Color, filled: Bool,
                      completed: Bool = false, declined: Bool = false) -> some View {
        let isSelected = model.selection == item
        let identifier = switch item {
        case .event(let id): "month-event-\(id)"
        case .task(let id): "month-task-\(id)"
        case .plan(let id): "month-plan-\(id)"
        case .suggestion(let id): "month-suggestion-\(id)"
        case .gap(let id): "month-gap-\(id)"
        case .catchUp(let id): "month-catch-up-\(id)"
        }
        // An event spanning several cells shows its detail from the first one.
        let detailId: String? = if case .event(let id) = item, layout.day(of: item) == day { id } else { nil }
        return HStack(spacing: 4) {
            if let label = model.jumpLabel(for: item) {
                // Jump mode: the label takes the dot's place.
                JumpBadge(label: label)
                    .accessibilityIdentifier("\(identifier)-jump")
            } else if declined {
                Image(systemName: DeclinedInviteStyle.symbol)
                    .font(.system(size: 8))
                    .foregroundStyle(DeclinedInviteStyle.ink)
                    .accessibilityHidden(true)
            } else if completed {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(tint)
            } else {
                Circle()
                    .fill(filled ? tint : .clear)
                    .overlay(Circle().strokeBorder(tint, lineWidth: 1))
                    .frame(width: 7, height: 7)
            }
            Text(text)
                .font(.caption2)
                .strikethrough(completed)
                .lineLimit(1)
                .foregroundStyle(declined ? DeclinedInviteStyle.ink : Color.primary)
                .accessibilityIdentifier(identifier)
                .accessibilityValue(declined ? "Declined" : "")
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 1)
        .background(isSelected ? FloridaStyle.ink.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 3))
        .declinedInviteOutline(declined, radius: 3)
        .contentShape(Rectangle())
        .onClick { isDouble in
            if model.jumpLabel(for: item) != nil {
                model.selectJumped(item)
            } else {
                model.select(item, in: .calendar)
                if isDouble { model.editSelection() }
            }
        }
        .eventDetailPopover(model, eventId: detailId)
    }
}
