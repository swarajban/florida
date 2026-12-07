import AppKit
import FloridaKit
import SwiftUI

struct CalendarsToolbarButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let status = model.calendarActivation.status(in: model.calendars)
        Button {
            model.run(.toggleCalendars)
        } label: {
            HStack(spacing: 5) {
                ZStack {
                    if status != nil {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "calendar")
                    }
                }
                .frame(width: 16, height: 16)
                Text("Calendars")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(!model.canToggleCalendars)
        .help([status, "Calendars (\(MacKeymap.default.shortcut(for: .toggleCalendars)))",
               MacKeymap.calendarChecklistHint].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityLabel("Calendars")
        .accessibilityValue(status ?? "")
        .accessibilityIdentifier("calendar-visibility-button")
        .popover(isPresented: $model.isCalendarsPopoverOpen, arrowEdge: .bottom) {
            CalendarVisibilityChecklist()
                .onExitCommand { model.isCalendarsPopoverOpen = false }
        }
    }
}

private struct CalendarVisibilityChecklist: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var highlight: String?

    private var hasQuery: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sections: [(id: String, title: String, calendars: [CalendarInfo])] {
        let byAccount = Dictionary(grouping: model.calendars, by: \.accountId)
        let accounts = model.accounts.filter { byAccount[$0.id] != nil }
        let accountIDs = Set(accounts.map(\.id))
        var sections = accounts.map { ($0.id, "\($0.label) · \($0.email)", byAccount[$0.id] ?? []) }
        let other = model.calendars.filter { !accountIDs.contains($0.accountId) }
        if !other.isEmpty { sections.append(("", "Other calendars", other)) }
        return sections
    }

    var body: some View {
        @Bindable var model = model
        let sections = sections
        let calendars = CalendarVisibilitySearch.ranked(sections.flatMap(\.calendars), query: query)
        let highlightedID = CalendarVisibilitySearch.highlightedID(in: calendars.map(\.id), keeping: highlight)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Calendars").font(.headline)
                Spacer()
                Button("Done") { model.isCalendarsPopoverOpen = false }
                    .buttonStyle(.borderless)
            }
            Toggle("Tasks on Calendar", isOn: $model.showTasksOnCalendar)
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("calendar-visibility-row-tasks")
            Divider()
            SelectorInput(
                text: Binding(get: { query }, set: { query = $0; highlight = nil }),
                placeholder: "Filter calendars", identifier: "calendar-visibility-search",
                command: { _ in false }, onKeyDown: handleKeyDown
            )
            .frame(height: 24)
            .help(MacKeymap.calendarChecklistHint)
            .accessibilityHint(MacKeymap.calendarChecklistHint)
            if calendars.isEmpty {
                Text(model.calendars.isEmpty ? "No calendars connected" : "No matching calendars")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if hasQuery {
                                rows(calendars, highlightedID: highlightedID)
                            } else {
                                ForEach(sections, id: \.id) { section in
                                    sectionHeader(section.title)
                                    rows(section.calendars, highlightedID: highlightedID)
                                }
                            }
                        }
                    }
                    .frame(height: min(270, CGFloat(calendars.count * 30 + (hasQuery ? 0 : sections.count * 26))))
                    .onChange(of: highlightedID) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                    .onChange(of: query) {
                        if let highlightedID { proxy.scrollTo(highlightedID, anchor: .top) }
                    }
                }
            }
            Text("Changes what you see. Scheduling rules stay the same.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(width: 360)
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard model.isCalendarsPopoverOpen,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let key = event.charactersIgnoringModifiers == " " ? "space" : KeyChord(event: event)?.key
        else { return false }
        if key == "escape" {
            model.isCalendarsPopoverOpen = false
            return true
        }
        guard ["up", "down", "space", "return"].contains(key) else { return false }
        let ids = CalendarVisibilitySearch.ranked(sections.flatMap(\.calendars), query: query).map(\.id)
        let current = CalendarVisibilitySearch.highlightedID(in: ids, keeping: highlight)
        if key == "up" || key == "down" {
            highlight = CalendarVisibilitySearch.moveHighlight(in: ids, from: current, down: key == "down")
        } else if !event.isARepeat, let id = current {
            model.toggleCalendarVisibility(id: id)
        }
        return true
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(height: 26)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func rows(_ calendars: [CalendarInfo], highlightedID: String?) -> some View {
        ForEach(calendars) { calendar in
            row(calendar)
                .background(calendar.id == highlightedID ? Color.accentColor.opacity(0.18) : .clear,
                            in: RoundedRectangle(cornerRadius: 4))
                .id(calendar.id)
        }
    }

    private func row(_ calendar: CalendarInfo) -> some View {
        let syncing = model.calendarActivation.syncingCalendarIds.contains(calendar.id)
        let readOnly = calendar.accessRole == "reader" || calendar.accessRole == "freeBusyReader"
        let account = hasQuery ? model.calendarAccountDisambiguation(for: calendar) : nil
        return Toggle(isOn: Binding(
            get: { model.calendarsById[calendar.id]?.selected ?? calendar.selected },
            set: { model.setCalendarSelected(id: calendar.id, selected: $0) }
        )) {
            HStack(spacing: 8) {
                Circle()
                    .fill(calendar.tint)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(calendar.summary).lineLimit(1)
                if let account {
                    Text(account).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if readOnly {
                    Text("read-only")
                        .font(.caption2)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .foregroundStyle(.secondary)
                        .background(.quaternary, in: Capsule())
                        .fixedSize()
                }
                Spacer(minLength: 0)
                if syncing {
                    ProgressView().controlSize(.mini)
                    Text("Syncing…").font(.caption).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel(calendar.summary + (account.map { ", \($0)" } ?? "")
                            + (readOnly ? ", read-only" : "") + (syncing ? ", syncing" : ""))
        .accessibilityIdentifier("calendar-visibility-row-\(calendar.id)")
        .frame(height: 30)
    }
}
