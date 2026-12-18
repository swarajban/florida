import FloridaKit
import SwiftUI
#if os(macOS)
import AppKit
import Combine
#endif

struct EventQuickAddComposer: View {
    private enum Field: String, Identifiable {
        case date, time, calendar, recurrence, location, title
        var id: String { rawValue }

        #if os(macOS)
        var focus: EventComposerKeys.Focus {
            switch self {
            case .date: .date
            case .time: .time
            case .calendar: .calendar
            case .recurrence: .recurrence
            case .location: .location
            case .title: .title
            }
        }
        #endif
    }

    let calendars: [CalendarInfo]
    let accounts: [GoogleAccount]
    let calendar: Calendar
    let onSave: (CalendarEvent, EventRecurrence?, [EventAttendeeWrite]?) -> Bool
    let onCancel: () -> Void
    let onOpenEditor: (CalendarEvent, EventRecurrence?) -> Void
    @State private var session: EventQuickAddSession
    @State private var guests = EventGuestEntry()
    @State private var activeField: Field?
    @State private var error: String?
    #if os(iOS)
    @State private var resumeInputAfterCorrection = false
    @State private var inputFocused = false
    @State private var correctionFocused = false
    #else
    @FocusState private var focus: EventComposerKeys.Focus?
    @State private var returnFocus: EventComposerKeys.Focus?
    @State private var editText = ""
    @State private var editError: String?
    @State private var dateCursor = Date()
    @State private var timeDraft: EventQuickAddSession?
    @State private var highlighted = 0
    @State private var repeatInterval = "1"
    @State private var repeatCount = "10"
    @State private var repeatLimited = false
    @State private var guestSuggestionsOpen = false
    @State private var inputCaret = EventComposerInputCaret()
    @State private var linkDestinationOverride: QuickAddLink.Destination?
    @Environment(AppModel.self) private var model
    #endif
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        event: CalendarEvent, calendars: [CalendarInfo], accounts: [GoogleAccount], calendar: Calendar,
        onSave: @escaping (CalendarEvent, EventRecurrence?, [EventAttendeeWrite]?) -> Bool,
        onCancel: @escaping () -> Void,
        onOpenEditor: @escaping (CalendarEvent, EventRecurrence?) -> Void
    ) {
        self.calendars = calendars
        self.accounts = accounts
        self.calendar = calendar
        self.onSave = onSave
        self.onCancel = onCancel
        self.onOpenEditor = onOpenEditor
        _session = State(initialValue: EventQuickAddSession(event: event, now: Date(), calendar: calendar))
    }

    private var destination: CalendarInfo? {
        session.destination(in: calendars, accounts: accounts)
    }

    private var canSave: Bool {
        session.validationMessage(in: calendars, accounts: accounts) == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("New Event").font(.headline)
                Spacer()
                #if os(macOS)
                Button { cancelOrCloseEditor() } label: { macHinted("Cancel", .cancel) }
                    .composerFocus($focus, on: .cancel)
                #else
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                #endif
            }
            .padding(20)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        input
                        #if os(macOS)
                        if let link {
                            QuickAddLinkPicker(selection: Binding(
                                get: { linkDestinationOverride ?? link.defaultDestination },
                                set: { linkDestinationOverride = $0; error = nil }),
                                offersEvent: true)
                                .composerFocus($focus, on: .linkDestination)
                        }
                        #endif
                        if savesEvent { eventFields }
                        if let message = error ?? visibleValidation {
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("event-quick-add-error")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
                .accessibilityIdentifier("event-quick-add-scroll")
                #if os(iOS)
                .scrollDismissesKeyboard(.interactively)
                #else
                .onChange(of: focus) { _, target in
                    if target == .editText || target == .allDay, let field = activeField, field != .calendar {
                        scroll.scrollTo(field)
                    } else if let target {
                        scroll.scrollTo(target)
                    }
                }
                #endif
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                #if os(macOS)
                if !savesEvent {
                    linkSaveAction
                } else {
                    eventActions
                }
                #else
                eventActions
                #endif
            }
            .padding(20)
        }
        .background(FloridaStyle.paper)
        .foregroundStyle(FloridaStyle.ink)
        .tint(FloridaStyle.ink)
        .environment(\.calendar, calendar)
        .environment(\.timeZone, calendar.timeZone)
        #if os(macOS)
        .background(EventComposerKeyMonitor(route: routeMacKey))
        .onAppear { focus = .input }
        .frame(width: 560, height: 540)
        #else
        .popover(item: $activeField) { field in
            correction(field)
        }
        .onAppear { inputFocused = true }
        .onChange(of: activeField) { _, field in
            if field == nil {
                inputFocused = resumeInputAfterCorrection
            }
        }
        #endif
    }

    private var savesEvent: Bool {
        #if os(macOS)
        linkDestination == .event
        #else
        true
        #endif
    }

    @ViewBuilder private var eventFields: some View {
        preview
        #if os(macOS)
        EventGuestsInput(entry: $guests, parsed: session.draft.attendees, compact: true,
            composerFocus: $focus, suggestionsOpen: $guestSuggestionsOpen)
        #else
        EventGuestsInput(entry: $guests, parsed: session.draft.attendees, compact: true)
        #endif
        Text("Saved locally; Google sends invitations on sync.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private var eventActions: some View {
        #if os(macOS)
        if activeField == .calendar {
            macCorrection(.calendar)
        }
        #endif
        destinationLabel
        actions
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if os(iOS)
            EventComposerTextField(
                placeholder: "Lunch tomorrow 12-1 at Blue Bottle #work",
                text: Binding(get: { session.text }, set: { updateText($0) }),
                focused: $inputFocused, identifier: "event-quick-add-input",
                onSubmit: { save(trigger: "input-return") })
            #else
            TextField("Lunch tomorrow 12-1 at Blue Bottle #work", text: Binding(
                get: { session.text },
                set: { updateText($0) }))
                .font(.body)
                .textFieldStyle(.plain)
                .composerFocus($focus, on: .input, text: true)
                .onSubmit { save(trigger: "input-return") }
                .onReceive(NotificationCenter.default.publisher(for: NSControl.textDidChangeNotification)) { change in
                    recordNativeEdit(change)
                }
                .accessibilityIdentifier("event-quick-add-input")
            #endif
            Text("Dates use month/day. Times use \(calendar.timeZone.identifier).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(FloridaStyle.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(FloridaStyle.rule))
        #if os(macOS)
        .quickAddLinkDrop(text: session.text, update: updateText)
        #endif
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { open(.title) } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(session.draft.title.isEmpty ? "Event title" : session.draft.title)
                        .font(.title3.weight(.medium))
                        .multilineTextAlignment(.leading)
                    Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                    #if os(macOS)
                    macKeyHint(.title)
                    #endif
                }
            }
            .buttonStyle(.plain)
            #if os(macOS)
            .composerFocus($focus, on: .title)
            #else
            .keyboardShortcut("6", modifiers: .command)
            #endif
            .accessibilityIdentifier("event-quick-add-title")
            #if os(macOS)
            if activeField == .title { macCorrection(.title) }
            #endif
            previewChips
            if session.hasCorrections {
                Button("Reset corrections") {
                    session.resetCorrections()
                    recordParse()
                    error = nil
                }
                .font(.caption)
                #if os(macOS)
                .composerFocus($focus, on: .reset)
                #endif
                    .accessibilityIdentifier("event-quick-add-reset")
                Text("Corrections stay as you type until reset.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var previewChips: some View {
        #if os(macOS)
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                chip(.date, value: dateText, symbol: "calendar", key: "1")
                chip(.time, value: timeText, symbol: "clock", key: "2")
            }
            if activeField == .date || activeField == .time {
                GridRow(alignment: .top) {
                    if activeField == .date {
                        macCorrection(.date).gridCellUnsizedAxes(.horizontal)
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    } else {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        macCorrection(.time).gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
            GridRow {
                chip(.recurrence, value: recurrenceText, symbol: "repeat", key: "4")
                chip(.location, value: session.draft.location ?? "Add location", symbol: "mappin.and.ellipse", key: "5")
            }
            if activeField == .recurrence || activeField == .location {
                GridRow(alignment: .top) {
                    if activeField == .recurrence {
                        macCorrection(.recurrence).gridCellUnsizedAxes(.horizontal)
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    } else {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        macCorrection(.location).gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
        }
        #else
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 10) {
                chip(.date, value: dateText, symbol: "calendar", key: "1")
                chip(.time, value: timeText, symbol: "clock", key: "2")
                chip(.calendar, value: destination?.summary ?? "Choose calendar", symbol: "tray", key: "3")
                chip(.recurrence, value: recurrenceText, symbol: "repeat", key: "4")
                chip(.location, value: session.draft.location ?? "Add location", symbol: "mappin.and.ellipse", key: "5")
            }
        } else {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    chip(.date, value: dateText, symbol: "calendar", key: "1")
                    chip(.time, value: timeText, symbol: "clock", key: "2")
                }
                GridRow {
                    chip(.calendar, value: destination?.summary ?? "Choose calendar", symbol: "tray", key: "3")
                    chip(.recurrence, value: recurrenceText, symbol: "repeat", key: "4")
                }
                GridRow {
                    chip(.location, value: session.draft.location ?? "Add location", symbol: "mappin.and.ellipse", key: "5")
                        .gridCellColumns(2)
                }
            }
        }
        #endif
    }

    private func chip(_ field: Field, value: String, symbol: String, key: KeyEquivalent) -> some View {
        Button { open(field) } label: {
            HStack(spacing: 8) {
                Label(value, systemImage: symbol)
                    .multilineTextAlignment(.leading)
                #if os(macOS)
                Spacer(minLength: 0)
                macKeyHint(field.focus)
                #endif
            }
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(FloridaStyle.panel, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(FloridaStyle.rule))
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .composerFocus($focus, on: field.focus)
        #else
        .keyboardShortcut(key, modifiers: .command)
        #endif
        .accessibilityIdentifier("event-quick-add-\(field.rawValue)")
    }

    private var destinationLabel: some View {
        Button { open(.calendar) } label: {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SAVING TO").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    if let destination {
                        let email = accounts.first { $0.id == destination.accountId }?.email ?? "Account unavailable"
                        Text(destination.summary).font(.subheadline.weight(.semibold))
                        if destination.summary != email {
                            Text(email).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Choose calendar").font(.subheadline)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                #if os(macOS)
                macKeyHint(.calendar)
                #endif
                Image(systemName: "chevron.down").font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .composerFocus($focus, on: .calendar)
        #endif
        .multilineTextAlignment(.leading)
        .accessibilityLabel(destinationAccessibilityLabel)
        .accessibilityIdentifier("event-quick-add-destination")
    }

    private var actions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button { showEditor() } label: {
                Label("Details", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.bordered)
            #if os(macOS)
            .composerFocus($focus, on: .details)
            #else
            .keyboardShortcut("e", modifiers: .command)
            #endif
            .disabled(session.event(in: calendars, accounts: accounts, allowUntitled: true) == nil)
            .accessibilityIdentifier("event-quick-add-details")
            Button { save(trigger: "add-action") } label: {
                HStack {
                    Label("Add event", systemImage: "plus")
                    #if os(macOS)
                    macKeyHint(.add, prominent: true)
                    #endif
                }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(FloridaStyle.paper)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSave || activeField != nil)
            .accessibilityIdentifier("event-quick-add-save")
            #if os(macOS)
            .composerFocus($focus, on: .add)
            #endif
        }
        .font(.subheadline.weight(.semibold))
    }

    #if os(iOS)
    private func correction(_ field: Field) -> some View {
        VStack(spacing: 0) {
            Form {
                switch field {
                case .title:
                    EventComposerTextField(
                        placeholder: "Title", text: Binding(get: { session.draft.title }, set: { session.setTitle($0) }),
                        focused: Binding(get: { correctionFocused }, set: { correctionFocused = $0 }),
                        identifier: "event-quick-add-edit-title", onSubmit: { activeField = nil })
                case .location:
                    EventComposerTextField(
                        placeholder: "Location", text: Binding(get: { session.draft.location ?? "" }, set: { session.setLocation($0) }),
                        focused: Binding(get: { correctionFocused }, set: { correctionFocused = $0 }),
                        identifier: "event-quick-add-edit-location", onSubmit: { activeField = nil })
                case .date:
                    DatePicker("Date", selection: Binding(get: { session.localStart }, set: { session.moveStart(to: $0) }), displayedComponents: .date)
                        .accessibilityIdentifier("event-quick-add-date-picker")
                case .time:
                    Toggle("All-day", isOn: Binding(get: { session.draft.allDay }, set: { session.setAllDay($0) }))
                        .accessibilityIdentifier("event-quick-add-all-day")
                    DatePicker("Starts", selection: Binding(get: { session.localStart }, set: { session.moveStart(to: $0) }), displayedComponents: session.draft.allDay ? [.date] : [.date, .hourAndMinute])
                        .accessibilityIdentifier("event-quick-add-start")
                    DatePicker("Ends", selection: Binding(get: { session.localEnd }, set: { session.setEnd($0) }), displayedComponents: session.draft.allDay ? [.date] : [.date, .hourAndMinute])
                        .accessibilityIdentifier("event-quick-add-end")
                case .calendar:
                    ForEach(orderedCalendars) { info in
                        Button {
                            session.chooseCalendar(info.id)
                            activeField = nil
                            error = nil
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(info.summary).font(.body.weight(.medium))
                                Text(accounts.first { $0.id == info.accountId }?.email ?? "Account unavailable")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityIdentifier("event-quick-add-calendar-\(info.id)")
                    }
                case .recurrence:
                    EventRecurrenceSection(recurrence: Binding(get: { session.draft.recurrence }, set: { session.setRecurrence($0) }), timeZone: calendar.timeZone.identifier)
                }
            }
            .formStyle(.grouped)
            Button("Done") { activeField = nil }
                .keyboardShortcut(.defaultAction)
                .padding()
                .accessibilityIdentifier("event-quick-add-correction-done")
        }
        .onSubmit { activeField = nil }
        .onAppear {
            DispatchQueue.main.async { correctionFocused = field == .title || field == .location }
        }
        .environment(\.calendar, calendar)
        .environment(\.timeZone, calendar.timeZone)
        .presentationDetents([.medium, .large])
    }
    #endif

    private var orderedCalendars: [CalendarInfo] {
        calendars.filter { $0.accessRole == "owner" || $0.accessRole == "writer" }
            .sorted { CalendarInfo.isPreferredForNewEvents($0, $1, accounts: accounts) }
    }

    private var destinationAccessibilityLabel: String {
        guard let destination else { return "Choose a calendar and account before saving." }
        let account = accounts.first { $0.id == destination.accountId }?.email ?? "Account unavailable"
        return "Saving to \(destination.summary), account \(account)"
    }

    private var dateText: String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).month(.abbreviated).day().year()
        let start = session.localStart.formatted(style)
        if session.draft.allDay, !calendar.isDate(session.localStart, inSameDayAs: session.localEnd) {
            return "\(start)–\(session.localEnd.formatted(style))"
        }
        return start
    }

    private var timeText: String {
        guard !session.draft.allDay else { return "All day" }
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).hour().minute()
        let end = session.draft.endAt.formatted(style)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: session.draft.startAt), to: calendar.startOfDay(for: session.draft.endAt)).day ?? 0
        let endDay = days == 0 ? "" : " (+\(days) \(days == 1 ? "day" : "days"))"
        return "\(session.draft.startAt.formatted(style))–\(end)\(endDay)"
    }

    private var recurrenceText: String {
        guard let rule = session.draft.recurrence else { return "Does not repeat" }
        let unit: String = switch rule.frequency {
        case .daily: "day"
        case .weekly: "week"
        case .monthly: "month"
        case .yearly: "year"
        }
        let count = rule.count.map { " · \($0) times" } ?? ""
        return "Every \(rule.interval) \(unit)\(rule.interval == 1 ? "" : "s")\(count)"
    }

    private var visibleValidation: String? {
        if session.text.isEmpty, destination != nil { return nil }
        return session.validationMessage(in: calendars, accounts: accounts)
    }

    private func open(_ field: Field) {
        #if os(macOS)
        openMacEditor(field)
        #else
        if activeField == nil {
            resumeInputAfterCorrection = inputFocused
        }
        inputFocused = false
        activeField = field
        #endif
    }

    private func showEditor() {
        guard var event = session.event(in: calendars, accounts: accounts, allowUntitled: true) else { return }
        if let attendees = guests.write(isNew: true, parsed: session.draft.attendees) {
            event.attendees = EventAttendeeWrite.merging(attendees, into: [])
        }
        #if os(macOS)
        focus = nil
        #else
        inputFocused = false
        #endif
        onOpenEditor(event, session.draft.recurrence)
    }

    private func save(trigger: String) {
        #if os(macOS)
        if let link, !savesEvent {
            guard activeField == nil else { return }
            switch linkDestination {
            case .later:
                error = model.saveQuickAddLink(link)
            case .task:
                let draft = QuickAddParser.parse(session.text, now: Date(), calendar: model.taskListCalendar)
                error = model.createTask(from: draft) ? nil : (model.statusMessage ?? "Could not save the task locally.")
            case .event:
                return
            }
            if error == nil { onCancel() }
            return
        }
        #endif
        guard canSave, activeField == nil, let event = session.event(in: calendars, accounts: accounts) else { return }
        #if os(macOS)
        let recorder = DiagnosticsRecorder.shared
        if recorder.isRecording {
            let activation: String = switch NSApp.currentEvent?.type {
            case .keyDown, .keyUp: "keyboard"
            case .leftMouseDown, .leftMouseUp: "pointer"
            default: "other"
            }
            var fields: [String: DiagnosticsRecorder.Field] = [
                "trigger": .value(trigger), "activation": .value(activation),
                "mirror": .redactedText(session.text), "parsed": .redactedText(session.draft.title),
                "title": .redactedText(event.summary ?? ""),
            ]
            if let editor = focusedMacEditor { fields["buffer"] = .redactedText(editor.string) }
            recorder.record("event-quick-add", "submit", fields)
        }
        #endif
        if !onSave(event, session.draft.recurrence, guests.write(isNew: true, parsed: session.draft.attendees)) {
            error = "Could not save locally. Your draft is still here; check the app’s error and try again."
        }
    }

    private func updateText(_ text: String) {
        session.updateText(text)
        #if os(macOS)
        if linkDestinationOverride != nil, link == nil { linkDestinationOverride = nil }
        #endif
        recordParse()
        error = nil
    }

    private func recordParse() {
        DiagnosticsRecorder.shared.record("event-quick-add", "parser", [
            "input": .redactedText(session.text),
            "title": .redactedText(session.draft.title),
        ])
    }

    #if os(macOS)
    private var link: QuickAddLink? {
        QuickAddLink(in: session.text)
    }

    private var linkDestination: QuickAddLink.Destination {
        guard let link else { return .event }
        return linkDestinationOverride ?? link.defaultDestination
    }

    private var linkSaveAction: some View {
        HStack {
            Spacer()
            Button {
                save(trigger: "add-action")
            } label: {
                macHinted(linkDestination == .later ? "Save to Later" : "Add task", .add, prominent: true)
            }
            .buttonStyle(.borderedProminent)
            .composerFocus($focus, on: .add)
            .disabled(activeField != nil)
            .accessibilityIdentifier("event-quick-add-save-link")
        }
    }

    private var focusedMacEditor: NSTextView? {
        guard focus == .input, activeField == nil,
              let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor else { return nil }
        return editor
    }

    private func recordNativeEdit(_ change: Notification) {
        let recorder = DiagnosticsRecorder.shared
        guard recorder.isRecording, let field = change.object as? NSTextField,
              let editor = focusedMacEditor, field.currentEditor() === editor else { return }
        let selection = editor.selectedRange()
        recorder.record("event-quick-add", "buffer", [
            "buffer": .redactedText(editor.string), "marked": .value(String(editor.hasMarkedText())),
            "selection": .value("\(selection.location):\(selection.length)"),
        ])
    }
    #endif
}

#if os(macOS)
extension EventQuickAddComposer {
    private typealias Target = EventComposerKeys.Focus

    private var mainFocusOrder: [Target] {
        EventComposerKeys.focusOrder(event: savesEvent, link: link != nil, reset: session.hasCorrections,
            guestEmails: guests.combined(parsed: session.draft.attendees).map(\.email),
            canAddGuest: GuestSuggestion.isEmail(guests.input.trimmingCharacters(in: .whitespacesAndNewlines)),
            canOpenDetails: session.event(in: calendars, accounts: accounts, allowUntitled: true) != nil,
            canSave: !savesEvent || canSave)
    }

    private var editorFocusOrder: [Target] {
        guard let field = activeField else { return [] }
        return EventComposerKeys.editorOrder(for: field.focus, allDay: timeDraft?.draft.allDay == true,
            repeats: highlightedOption?.id != "none" && highlightedOption != nil, limited: repeatLimited)
    }

    private func openMacEditor(_ field: Field) {
        if activeField == field {
            focus = editorFocusOrder.first
            return
        }
        if activeField != nil {
            guard acceptEdit(restore: false) else { return }
        } else {
            returnFocus = focus
            if focus == .input { inputCaret.capture() }
        }
        let rule = session.draft.recurrence
        editError = nil
        editText = switch field {
        case .title: session.draft.title
        case .location: session.draft.location ?? ""
        default: ""
        }
        dateCursor = session.localStart
        timeDraft = field == .time ? session : nil
        highlighted = switch field {
        case .calendar: orderedCalendars.firstIndex { $0.id == destination?.id } ?? 0
        case .recurrence: Self.repeatOptions.firstIndex { $0.id == (rule?.frequency.rawValue ?? "none") } ?? 0
        default: 0
        }
        repeatInterval = String(rule?.interval ?? 1)
        repeatCount = String(rule?.count ?? 10)
        repeatLimited = rule?.count != nil
        focus = nil
        activeField = field
    }

    private func closeEditor(restore: Bool = true) {
        guard let field = activeField else { return }
        activeField = nil
        if restore {
            focus = returnFocus ?? field.focus
            if focus == .input {
                Task { @MainActor in
                    await Task.yield()
                    guard activeField == nil, focus == .input else { return }
                    inputCaret.restore()
                }
            }
            returnFocus = nil
        }
    }

    private func cancelOrCloseEditor() {
        if activeField != nil { closeEditor() }
        else if focus == .guests, guestSuggestionsOpen { guestSuggestionsOpen = false }
        else { onCancel() }
    }

    private func routeMacKey(_ event: NSEvent) -> Bool {
        guard let chord = KeyChord(event: event) else { return false }
        if let editor = event.window?.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        if let binding = EventComposerKeys.shortcuts.first(where: { $0.chord == chord }) {
            guard !event.isARepeat else { return true }
            switch binding.target {
            case .cancel: cancelOrCloseEditor()
            case .add:
                if activeField == nil || acceptEdit() { save(trigger: "add-action") }
            case .guests where savesEvent:
                if activeField == nil || acceptEdit(restore: false) { focus = .guests }
            case .details where savesEvent:
                if activeField == nil || acceptEdit(restore: false) { showEditor() }
            default:
                if savesEvent, let field = [Field.title, .date, .time, .calendar, .recurrence, .location]
                    .first(where: { $0.focus == binding.target }) { open(field) }
            }
            return true
        }
        if chord.key == "tab", chord.modifiers.isSubset(of: [.shift]) {
            let backwards = chord.modifiers.contains(.shift)
            if let field = activeField {
                if let target = EventComposerKeys.step(from: focus, in: editorFocusOrder, backwards: backwards, wrapping: false) {
                    focus = target
                } else {
                    if !acceptEdit(restore: false) { closeEditor(restore: false) }
                    focus = EventComposerKeys.step(from: field.focus, in: mainFocusOrder, backwards: backwards, wrapping: true)
                }
            } else {
                focus = EventComposerKeys.step(from: focus, in: mainFocusOrder, backwards: backwards, wrapping: true)
            }
            return true
        }
        guard chord.modifiers.isEmpty, let focus else { return false }
        if focus == .linkDestination, chord.key == "left" || chord.key == "right" {
            let destinations: [QuickAddLink.Destination] = [.later, .task, .event]
            let index = destinations.firstIndex(of: linkDestination) ?? 0
            let next = min(destinations.count - 1, max(0, index + (chord.key == "right" ? 1 : -1)))
            linkDestinationOverride = destinations[next]
            error = nil
            return true
        }
        if let field = activeField, editorFocusOrder.contains(focus) {
            switch chord.key {
            case "return":
                if !event.isARepeat { _ = acceptEdit() }
                return true
            case "space" where focus == .allDay: toggleAllDay(); return true
            case "space" where focus == .limit: repeatLimited.toggle(); return true
            case "space" where focus == .month || focus == .done: _ = acceptEdit(); return true
            case "up", "down", "left", "right":
                return nudge(field, focus: focus, key: chord.key)
            default: return false
            }
        }
        guard chord.key == "return" || chord.key == "space" else { return false }
        if let field = [Field.title, .date, .time, .calendar, .recurrence, .location].first(where: { $0.focus == focus }) {
            if !event.isARepeat { open(field) }
        } else {
            switch focus {
            case .add: if !event.isARepeat { save(trigger: "add-action") }
            case .cancel: if !event.isARepeat { cancelOrCloseEditor() }
            case .details: if !event.isARepeat { showEditor() }
            case .reset: session.resetCorrections(); recordParse(); error = nil; self.focus = .location
            case .guestAdd: guests.commitInput(); self.focus = .guests
            case .guestRemove(let email): guests.remove(email); self.focus = .guests
            default: return false
            }
        }
        return true
    }

    private func macHinted(_ title: String, _ target: Target, prominent: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(title)
            macKeyHint(target, prominent: prominent)
        }
    }

    @ViewBuilder private func macCorrection(_ field: Field) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch field {
            case .date:
                editorInput("Date, e.g. Fri or 12/26", id: "event-quick-add-edit-date")
                monthGrid
            case .time:
                if timeDraft?.draft.allDay != true {
                    editorInput("Time, e.g. 3pm or 3–4:30pm", id: "event-quick-add-start")
                    if let draft = timeDraft?.draft {
                        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).hour().minute()
                        Text("\(draft.startAt.formatted(style)) – \(draft.endAt.formatted(style))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("All-day", isOn: Binding(get: { timeDraft?.draft.allDay == true }, set: { _ in toggleAllDay() }))
                    .composerFocus($focus, on: .allDay)
                    .accessibilityIdentifier("event-quick-add-all-day")
            case .calendar, .recurrence:
                editorInput(field == .calendar ? "Find calendar…" : "Find repeat frequency…",
                    id: "event-quick-add-\(field.rawValue)-search")
                choiceList
                if field == .recurrence, let option = highlightedOption, option.id != "none" {
                    LabeledContent("Repeat interval") {
                        TextField("Repeat interval", text: $repeatInterval)
                            .frame(width: 52)
                            .composerFocus($focus, on: .interval, text: true)
                    }
                    Toggle("Limit occurrences", isOn: $repeatLimited)
                        .composerFocus($focus, on: .limit)
                    if repeatLimited {
                        LabeledContent("Occurrences") {
                            TextField("Occurrences", text: $repeatCount)
                                .frame(width: 52)
                                .composerFocus($focus, on: .count, text: true)
                        }
                    }
                }
            case .title: editorInput("Title", id: "event-quick-add-edit-title")
            case .location: editorInput("Location", id: "event-quick-add-edit-location")
            }
            if let editError { Text(editError).font(.caption).foregroundStyle(.red) }
            Button("Done") { _ = acceptEdit() }
                .composerFocus($focus, on: .done)
                .accessibilityIdentifier("event-quick-add-correction-done")
        }
        .padding(12)
        .frame(width: field == .calendar ? 320 : 240, alignment: .leading)
        .background(FloridaStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(FloridaStyle.rule).allowsHitTesting(false))
        .id(field)
        .onAppear {
            DispatchQueue.main.async {
                guard activeField == field, focus == nil else { return }
                focus = editorFocusOrder.first
            }
        }
    }

    private func editorInput(_ title: String, id: String) -> some View {
        TextField(title, text: Binding(get: { editText }, set: {
            editText = $0
            editError = nil
            highlighted = 0
            if activeField == .date, let day = typedDate { dateCursor = day }
        }))
        .composerFocus($focus, on: .editText, text: true)
        .accessibilityIdentifier(id)
    }

    private struct Choice: Identifiable {
        let id: String
        let title: String
        var subtitle: String? = nil
    }

    private static let repeatOptions = [Choice(id: "none", title: "Does not repeat")]
        + EventRecurrence.Frequency.allCases.map { Choice(id: $0.rawValue, title: $0.rawValue.capitalized) }

    private var choices: [Choice] {
        let options = activeField == .calendar ? orderedCalendars.map { info in
            Choice(id: info.id, title: info.summary,
                subtitle: accounts.first { $0.id == info.accountId }?.email ?? "Account unavailable")
        } : Self.repeatOptions
        return SelectorSearch.rankedIndices(in: options.map { "\($0.title) \($0.subtitle ?? "")" }, query: editText)
            .map { options[$0] }
    }

    private var highlightedOption: Choice? { choices.dropFirst(highlighted).first }

    private var choiceList: some View {
        let items = choices
        let isCalendar = activeField == .calendar
        return ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 2) {
                    if items.isEmpty { Text("No matches").font(.caption).foregroundStyle(.secondary) }
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, option in
                        Button {
                            highlighted = index
                            _ = acceptEdit()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title).lineLimit(1)
                                if let subtitle = option.subtitle { Text(subtitle).font(.caption2).lineLimit(1) }
                            }
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, minHeight: isCalendar ? 34 : 22, alignment: .leading)
                            .background(highlighted == index ? Color.accentColor.opacity(0.18) : .clear,
                                in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(highlighted == index ? .isSelected : [])
                        .accessibilityIdentifier("event-quick-add-\(isCalendar ? "calendar" : "repeat")-\(option.id)")
                        .id(option.id)
                    }
                }
            }
            .frame(height: CGFloat(max(1, min(4, items.count)) * (isCalendar ? 36 : 24)))
            .onChange(of: highlightedOption?.id, initial: true) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    private var typedDate: Date? {
        guard case .date(let day, false) = DateEntry.parse(editText, now: Date(), calendar: calendar) else { return nil }
        return day
    }

    private var monthGrid: some View {
        let first = calendar.dateInterval(of: .month, for: dateCursor)?.start ?? dateCursor
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let days = calendar.range(of: .day, in: .month, for: first)?.count ?? 0
        return VStack(spacing: 4) {
            HStack {
                Button { moveDate(.month, -1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(dateCursor.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.wide).year()))
                    .font(.caption.weight(.semibold))
                Spacer()
                Button { moveDate(.month, 1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(0..<7, id: \.self) { column in
                    Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + column) % 7])
                        .font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(0..<(offset + days), id: \.self) { cell in
                    if cell < offset { Color.clear.frame(height: 22) }
                    else if let day = calendar.date(byAdding: .day, value: cell - offset, to: first) {
                        let selected = calendar.isDate(day, inSameDayAs: dateCursor)
                        Button {
                            dateCursor = day
                            editText = ""
                            editError = nil
                            focus = .month
                        } label: {
                            Text("\(cell - offset + 1)").font(.caption)
                                .frame(maxWidth: .infinity, minHeight: 22)
                                .background(selected ? Color.accentColor.opacity(0.18) : .clear,
                                    in: RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(day.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.wide).day()))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
        .composerFocus($focus, on: .month)
        .accessibilityIdentifier("event-quick-add-date-picker")
    }

    private func moveDate(_ component: Calendar.Component, _ amount: Int) {
        dateCursor = calendar.date(byAdding: component, value: amount, to: dateCursor) ?? dateCursor
        editText = ""
        editError = nil
    }

    private func nudge(_ field: Field, focus: Target, key: String) -> Bool {
        let delta = key == "up" ? 1 : -1
        if field == .date, focus == .month {
            let days = switch key { case "left": -1; case "right": 1; case "up": -7; default: 7 }
            moveDate(.day, days)
            return true
        }
        guard focus == .editText, key == "up" || key == "down" else { return false }
        switch field {
        case .date: moveDate(.day, delta)
        case .time:
            if updateTimeDraft(), var draft = timeDraft {
                draft.moveStart(to: draft.localStart.addingTimeInterval(Double(delta * 15 * 60)))
                timeDraft = draft
            }
        case .recurrence, .calendar:
            let count = choices.count
            if count > 0 { highlighted = (highlighted + (key == "down" ? 1 : count - 1)) % count }
        default: return false
        }
        return true
    }

    private func updateTimeDraft() -> Bool {
        guard var draft = timeDraft, !draft.draft.allDay,
              !editText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }
        let duration = draft.localEnd.timeIntervalSince(draft.localStart)
        guard let range = EventQuickAddParser.editedTime(editText, on: draft.localStart, duration: duration, calendar: calendar) else {
            editError = "Enter a time like 3pm or 3–4:30pm."
            return false
        }
        draft.moveStart(to: range.start)
        draft.setEnd(range.end)
        timeDraft = draft
        editText = ""
        editError = nil
        return true
    }

    private func toggleAllDay() {
        guard updateTimeDraft(), var draft = timeDraft else { return }
        draft.setAllDay(!draft.draft.allDay)
        timeDraft = draft
        focus = .allDay
    }

    @discardableResult private func acceptEdit(restore: Bool = true) -> Bool {
        guard let field = activeField else { return true }
        switch field {
        case .title: if editText != session.draft.title { session.setTitle(editText) }
        case .location: if editText != (session.draft.location ?? "") { session.setLocation(editText) }
        case .time:
            guard updateTimeDraft(), let draft = timeDraft else { return false }
            session.applyScheduleCorrection(from: draft)
        case .date:
            guard editText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || typedDate != nil else {
                editError = "Enter a date like Fri or 12/26."
                return false
            }
            if !calendar.isDate(session.localStart, inSameDayAs: dateCursor) {
                let clock = calendar.dateComponents([.hour, .minute, .second], from: session.localStart)
                let day = session.draft.allDay ? dateCursor : calendar.date(bySettingHour: clock.hour ?? 0,
                    minute: clock.minute ?? 0, second: clock.second ?? 0, of: dateCursor) ?? dateCursor
                session.moveStart(to: day)
            }
        case .calendar:
            guard let choice = highlightedOption else { return false }
            session.chooseCalendar(choice.id)
        case .recurrence:
            guard let choice = highlightedOption else { return false }
            if let frequency = EventRecurrence.Frequency(rawValue: choice.id) {
                let count = repeatLimited ? Int(repeatCount) : nil
                guard let interval = Int(repeatInterval), (1...99).contains(interval),
                      !repeatLimited || count.map({ (1...999).contains($0) }) == true else {
                    editError = "Use an interval of 1–99 and a limit of 1–999."
                    return false
                }
                session.setRecurrence(EventRecurrence(frequency: frequency, interval: interval,
                    timeZone: session.draft.recurrence?.timeZone ?? calendar.timeZone.identifier, count: count))
            } else {
                session.setRecurrence(nil)
            }
        }
        error = nil
        closeEditor(restore: restore)
        return true
    }
}
#endif

struct EventGuestsInput: View {
    @Environment(AppModel.self) private var model
    @Binding var entry: EventGuestEntry
    var parsed: [String] = []
    var existing: [EventAttendee] = []
    var compact = false
    @State private var suggestions: [GuestSuggestion] = []
    #if os(macOS)
    var composerFocus: FocusState<EventComposerKeys.Focus?>.Binding?
    var suggestionsOpen: Binding<Bool>?
    @State private var highlightedSuggestion: Int?
    #endif

    private var matchingSuggestions: [GuestSuggestion] {
        let emails = Set(entry.combined(parsed: parsed).map(\.email))
        return suggestions.filter { !emails.contains($0.email) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(entry.combined(parsed: parsed), id: \.email) { guest in
                HStack(spacing: 8) {
                    if let attendee = existing.first(where: { $0.email.lowercased() == guest.email }) {
                        Image(systemName: rsvpSymbol(attendee.responseStatus))
                            .accessibilityLabel(attendee.responseStatus == "needsAction" ? "Awaiting response" : attendee.responseStatus)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if let name = guest.displayName { Text(name).font(.subheadline) }
                        Text(guest.email).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Button { entry.remove(guest.email) } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(guest.email)")
                    #if os(macOS)
                    .composerFocus(composerFocus, on: .guestRemove(guest.email))
                    #endif
                }
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("event-guest-\(guest.email)")
            }
            HStack {
                TextField(compact ? "Add guests" : "Add guest email or name", text: $entry.input)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #else
                    .composerFocus(composerFocus, on: .guests, text: true)
                    #endif
                    .onSubmit { entry.commitInput() }
                    .accessibilityIdentifier("event-guest-input")
                #if os(macOS)
                if composerFocus != nil { macKeyHint(.guests) }
                #endif
                Button("Add") { entry.commitInput() }
                    .buttonStyle(.borderless)
                    #if os(macOS)
                    .composerFocus(composerFocus, on: .guestAdd)
                    #endif
                    .disabled(!GuestSuggestion.isEmail(entry.input.trimmingCharacters(in: .whitespacesAndNewlines)))
                    .accessibilityIdentifier("event-guest-add")
            }
            ForEach(Array(visibleSuggestions.enumerated()), id: \.element.email) { index, suggestion in
                Button {
                    entry.add(suggestion.email, displayName: suggestion.displayName)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        if let name = suggestion.displayName { Text(name) }
                        Text(suggestion.email).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    #if os(macOS)
                    .background(highlightedSuggestion == index && composerFocus?.wrappedValue == .guests
                        ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 4))
                    #endif
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                #if os(macOS)
                .accessibilityAddTraits(highlightedSuggestion == index && composerFocus?.wrappedValue == .guests ? .isSelected : [])
                #endif
                .accessibilityIdentifier("event-guest-suggestion-\(suggestion.email)")
            }
        }
        .onChange(of: entry.input) { _, value in
            #if os(macOS)
            highlightedSuggestion = nil
            #endif
            if let last = value.last, last == "," || last.isWhitespace { entry.commitInput() }
            let query = entry.input.trimmingCharacters(in: .whitespacesAndNewlines)
            suggestions = query.isEmpty ? [] : ((try? model.database?.guestSuggestions(query: query, limit: 5)) ?? [])
            #if os(macOS)
            suggestionsOpen?.wrappedValue = !matchingSuggestions.isEmpty
            #endif
        }
        #if os(macOS)
        .background {
            if composerFocus != nil { EventComposerKeyMonitor(route: routeGuestKey) }
        }
        #endif
    }

    private var visibleSuggestions: [GuestSuggestion] {
        #if os(macOS)
        if suggestionsOpen?.wrappedValue == false { return [] }
        #endif
        return matchingSuggestions
    }

    #if os(macOS)
    private func routeGuestKey(_ event: NSEvent) -> Bool {
        guard composerFocus?.wrappedValue == .guests, let key = KeyChord(event: event), key.modifiers.isEmpty,
              let editor = event.window?.firstResponder as? NSTextView, !editor.hasMarkedText() else { return false }
        let matches = matchingSuggestions
        switch key.key {
        case "up", "down":
            guard !matches.isEmpty else { return false }
            suggestionsOpen?.wrappedValue = true
            let step = key.key == "down" ? 1 : matches.count - 1
            highlightedSuggestion = highlightedSuggestion.map { ($0 + step) % matches.count }
                ?? (key.key == "down" ? 0 : matches.count - 1)
        case "return":
            if suggestionsOpen?.wrappedValue != false, let index = highlightedSuggestion, matches.indices.contains(index) {
                entry.add(matches[index].email, displayName: matches[index].displayName)
            } else if GuestSuggestion.isEmail(entry.input.trimmingCharacters(in: .whitespacesAndNewlines)) {
                entry.commitInput()
            } else if let match = visibleSuggestions.first {
                entry.add(match.email, displayName: match.displayName)
            }
        case "delete" where event.keyCode == 51 && entry.input.isEmpty:
            if let last = entry.combined(parsed: parsed).last { entry.remove(last.email) }
        default: return false
        }
        return true
    }
    #endif

    private func rsvpSymbol(_ status: String) -> String {
        switch status {
        case "accepted": "checkmark.circle"
        case "declined": "xmark.circle"
        case "tentative": "questionmark.circle"
        default: "clock"
        }
    }
}

#if os(macOS)
private func macKeyHint(_ target: EventComposerKeys.Focus, prominent: Bool = false) -> some View {
    Text(EventComposerKeys.shortcuts.first { $0.target == target }?.chord.shortcutLabel ?? "")
        .font(.caption2.monospaced())
        .foregroundStyle(prominent ? FloridaStyle.paper.opacity(0.82) : Color.secondary)
        .fixedSize()
        .accessibilityHidden(true)
}

private extension View {
    @ViewBuilder func composerFocus(
        _ focus: FocusState<EventComposerKeys.Focus?>.Binding?, on target: EventComposerKeys.Focus, text: Bool = false
    ) -> some View {
        if let focus {
            Group {
                if text { self.focused(focus, equals: target) }
                else { self.focusable().focused(focus, equals: target) }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(focus.wrappedValue == target ? Color.accentColor : .clear, lineWidth: 1.5)
                    .padding(-2)
                    .allowsHitTesting(false)
            }
            .id(target)
        } else {
            self
        }
    }
}

private struct EventComposerKeyMonitor: NSViewRepresentable {
    let route: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ view: Host, context: Context) { view.route = route }

    final class Host: NSView {
        var route: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            if window != nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    let handled = MainActor.assumeIsolated {
                        guard let self, let window = self.window, event.window === window else { return false }
                        return self.route?(event) == true
                    }
                    return handled ? nil : event
                }
            }
        }
    }
}

@MainActor
private final class EventComposerInputCaret {
    private weak var field: NSTextField?
    private var selection = NSRange(location: 0, length: 0)

    func capture() {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
              let field = editor.delegate as? NSTextField else { return }
        self.field = field
        selection = editor.selectedRange()
    }

    func restore() {
        guard let field, let window = field.window else { return }
        if let editor = window.firstResponder as? NSTextView,
           let current = editor.delegate as? NSTextField, current !== field { return }
        guard window.makeFirstResponder(field), let editor = field.currentEditor() as? NSTextView else { return }
        let length = (field.stringValue as NSString).length
        let start = min(selection.location, length)
        editor.setSelectedRange(NSRange(location: start, length: min(selection.length, length - start)))
    }
}
#endif
