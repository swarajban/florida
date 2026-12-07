import AppKit
import FloridaKit

extension AppModel {
    func toggleCalendarVisibility(id: String) {
        guard canToggleCalendars, let calendar = calendarsById[id] else { return }
        setCalendarSelected(id: id, selected: !calendar.selected)
    }

    func calendarAccountDisambiguation(for calendar: CalendarInfo) -> String? {
        guard calendars.contains(where: { $0.summary == calendar.summary && $0.accountId != calendar.accountId }) else {
            return nil
        }
        return accounts.first { $0.id == calendar.accountId }?.email ?? "Other calendars"
    }

    /// Asks `RootView` to open the Settings window on `tab`.
    func openSettings(_ tab: SettingsTab) {
        settingsTab = tab
        settingsRequest += 1
    }

    /// Runs a Mac command: shared commands go to `perform`, Mac-only ones are handled here.
    func run(_ command: MacCommand) {
        resetKeySequence()
        if availabilityShare != nil {
            if command == .core(.cancel) { cancel() }
            return
        }
        switch command {
        case .core(let shared):
            perform(shared)
        case .toggleCalendars:
            guard canToggleCalendars else { return }
            isCalendarsPopoverOpen.toggle()
        case .toggleTasksOnCalendar:
            guard !isSheetOpen else { return }
            showTasksOnCalendar.toggle()
        case .showDiagnostics:
            openSettings(.diagnostics)
        case .undo, .move, .acceptSuggestion, .newCategory, .showRoutine, .newTaskEditor,
             .doNow, .doneForNow, .repeatLast, .centerOnNow, .jumpToFirst, .jumpToLast,
             .editEvent, .respondYes, .respondMaybe, .respondNo,
             .showProjects, .showBrief, .showLater, .explain, .setDayHome, .setDayOffice, .setDayOff, .clearDayKind,
             .jump, .joinMeeting, .openEventResources, .cycleEventDayBlocking, .shareAvailability,
             .setDueDate, .someday, .openTaskSource, .toggleTaskGrouping:
            guard !isSheetOpen else { return }
            statusMessage = nil
            jump = nil
            switch command {
            case .undo: undo()
            case .move: openMovePicker()
            case .acceptSuggestion: acceptSuggestion()
            case .newCategory: isNewCategoryOpen = true
            case .showRoutine: openSettings(.routine)
            case .newTaskEditor: openNewTaskEditor()
            case .doNow: doNowSelection()
            case .doneForNow: doneForNowSelection()
            case .repeatLast: repeatLastAction()
            case .centerOnNow: centerOnNow()
            case .jumpToFirst: jumpToEdge(last: false)
            case .jumpToLast: jumpToEdge(last: true)
            case .editEvent: editEvent()
            case .respondYes: respondToEvent("accepted")
            case .respondMaybe: respondToEvent("tentative")
            case .respondNo: respondToEvent("declined")
            case .showProjects: isProjectsOpen = true
            case .showLater:
                if config != nil { isLaterOpen = true }
            case .showBrief:
                // An earlier failure is stale by the time the sheet is reopened.
                briefErrors = [:]
                isBriefOpen = true
            case .explain: explainSelection()
            case .setDayHome: setDay(selectedDay, kind: .home)
            case .setDayOffice: setDay(selectedDay, kind: .office)
            case .setDayOff: setDay(selectedDay, kind: .off)
            case .clearDayKind: clearDayOverride(on: selectedDay)
            case .jump: startJump()
            case .joinMeeting: joinMeeting()
            case .openEventResources: openEventResources()
            case .cycleEventDayBlocking: cycleEventDayBlocking()
            case .shareAvailability: startAvailability()
            case .setDueDate: openDueDatePicker()
            case .someday: markSomeday()
            case .openTaskSource: openTaskSource()
            case .toggleTaskGrouping:
                taskListGrouping = taskListGrouping == .dueDate ? .category : .dueDate
                statusMessage = "Grouped tasks by \(taskListGrouping.title.lowercased())"
            case .core, .toggleCalendars, .toggleTasksOnCalendar, .showDiagnostics: break
            }
        }
    }

    /// Runs one command. Synchronous: every state change lands before this returns, and anything
    /// that needs the network is started in the background.
    func perform(_ command: AppCommand) {
        resetKeySequence()
        if command == .cancel {
            cancel()
            return
        }
        if availabilityShare != nil {
            if command == .cancel { cancelAvailability() }
            return
        }
        if isSheetOpen, command != .cancel, command != .sync { return }
        statusMessage = nil
        // A command from a menu or the toolbar while the jump labels are up replaces them.
        jump = nil
        if RepeatableAction.repeatableCommands.contains(command), selectedTask != nil {
            lastAction = .command(command)
        }
        switch command {
        case .nextDay: moveDay(by: 1)
        case .previousDay: moveDay(by: -1)
        case .nextWeek: moveWeek(by: 1)
        case .previousWeek: moveWeek(by: -1)
        case .today: goToToday()
        case .goToDate: isGoToDateOpen = true
        case .viewDay: setViewMode(.day)
        case .viewWeek: setViewMode(.week)
        case .viewThreeDays: setViewMode(.threeDays)
        case .viewMonth: setViewMode(.month)
        case .focusNext: moveFocus(by: 1)
        case .focusPrevious: moveFocus(by: -1)
        case .toggleTasks:
            isTasksPaneVisible.toggle()
            if !isTasksPaneVisible, focus == .tasks {
                focus = .calendar
            }
            clearHiddenSelection()
        case .goToTasks:
            isTasksPaneVisible = true
            focus = .tasks
        case .goToCalendar: focus = .calendar
        case .commandPalette: togglePalette(mode: .command)
        case .search: openPalette(mode: .search)
        case .showHelp: isHelpOpen.toggle()
        case .newTask: openPalette(mode: .quickAdd)
        case .newEvent: openNewEventEditor()
        case .edit: editSelection()
        case .delete: deleteSelection()
        case .complete: completeSelection()
        case .pin: pinSelection(true)
        case .unpin: pinSelection(false)
        case .snooze: snoozeSelection()
        case .setPriorityAsap, .setPriorityHigh, .setPriorityMedium, .setPriorityLow:
            if let priority = command.priority {
                setPriority(priority)
            }
        case .openInGoogle: openSelectionInGoogle()
        case .copyLink: copyLink()
        case .cancel: cancel()
        case .sync: scheduleSync()
        }
    }

    /// Escape: closes the topmost overlay, else clears the selection and any pending key sequence.
    func cancel() {
        resetKeySequence()
        switch interaction {
        case .availability(_, let zoneOpen):
            if zoneOpen { isAvailabilityZoneOpen = false }
            else { cancelAvailability() }
        case .jumping:
            endJump()
        case .dragging:
            gridDrag = nil
        case .draftingEvent:
            transitionInteraction(to: .browsing)
        case .palette:
            closePalette()
        case .sheet(.projects(let editor)):
            if editor != nil { projectEditor = nil }
            else { isProjectsOpen = false }
        case .sheet(.eventMove):
            cancelEventMove()
        case .help, .eventPopover, .catchUpPopover, .calendarsPopover, .taskDueDate, .sheet:
            transitionInteraction(to: .browsing)
        case .browsing:
            selection = nil
        }
    }

    /// Return / `e` / double-click: tasks open the editor sheet, events their detail popover, and
    /// an event whose popover is already open its editor sheet. Project time opens Projects and
    /// the gym its routine, which is where each is changed.
    func editSelection() {
        if case .catchUp(let id)? = selection {
            catchUpDetailID = id
        } else if case .gap(let id)? = selection, let gap = gridLayout.gap(id: id) {
            openFitPicker(gap)
        } else if let block = selectedPlanBlock {
            if block.isCommitment {
                openSettings(.routine)
            } else {
                isProjectsOpen = true
            }
        } else if let task = selectedTask {
            editorTask = task
        } else if let event = selectedEvent {
            if eventDetailID == event.id {
                openEventEditor(event)
            } else {
                eventDetailID = event.id
            }
        } else {
            statusMessage = "Select a task or event first"
        }
    }

    func openSelectionInGoogle() {
        guard let event = selectedEvent else {
            statusMessage = selectedTask == nil ? "Select an event first" : "Tasks have no Google Calendar page"
            return
        }
        openInGoogle(event)
    }

    func openTaskSource() {
        guard let task = selectedTask else {
            statusMessage = "Select a task first"
            return
        }
        guard let url = task.source?.openURL else {
            statusMessage = "This task has no source link"
            return
        }
        open(url: url)
    }

    func openInGoogle(_ event: CalendarEvent) {
        guard let link = event.htmlLink, let url = URL(string: link) else {
            statusMessage = "This event has no Google Calendar link"
            return
        }
        open(url: url)
    }

    /// ⇧⌘C: an event's Google Calendar link, or a task's title.
    func copyLink() {
        if let event = selectedEvent {
            copyLink(of: event)
        } else if let task = selectedTask {
            copy(task.title)
        } else {
            statusMessage = "Nothing selected to copy"
        }
    }

    func copyLink(of event: CalendarEvent) {
        copy(event.htmlLink ?? event.summary ?? "")
    }

    private func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        showGhost("Copied")
    }

    func open(url: URL) {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "demoData"), UserDefaults.standard.bool(forKey: "uiRecordSourceOpens") {
            statusMessage = "Opened source: \(url.absoluteString)"
            return
        }
        #endif
        NSWorkspace.shared.open(url)
    }
}
