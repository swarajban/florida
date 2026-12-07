import FloridaKit
import Testing

struct CalendarShortcutTests {
    @Test func calendarCommandsMatchByNameAndEmailAlongsideExistingCommands() {
        let priya = CalendarInfo(id: "priya", accountId: "work", googleId: "priya@work.example",
                                 summary: "Priya Shah", accessRole: "reader", selected: false, updatedAt: .distantPast)
        let calendars = [priya]

        for query in ["pri", "@work.example", "show calendar pri"] {
            let matches = PaletteCommand.matching(query, calendars: calendars)
            guard case .calendar(let calendar) = matches.first else {
                Issue.record("Calendar was not the first match for \(query)")
                continue
            }
            #expect(calendar.id == priya.id)
        }
        guard case .command(.toggleCalendars) = PaletteCommand.matching("calendars", calendars: calendars).first else {
            Issue.record("Calendars checklist was not the first match")
            return
        }
    }

    @Test(arguments: [
        (AppCommand.previousWeek, ["[", "⌘←", "⇧H"]),
        (AppCommand.nextWeek, ["]", "⌘→", "⇧L"]),
    ])
    func weekShortcutsShowInHelpAndPalette(_ core: AppCommand, _ shortcuts: [String]) {
        let command = MacCommand.core(core)
        let keymap = MacKeymap.default
        #expect(keymap.problems().isEmpty)
        #expect(keymap.bindings(for: command).map(MacKeymap.display) == shortcuts)
        #expect(MacCommand.paletteCommands.contains(command))
        #expect(keymap.shortcut(for: command) == shortcuts.joined(separator: ", "))
        let help = keymap.helpSections().flatMap(\.items).first { $0.command == command }
        #expect(help?.shortcut == keymap.shortcut(for: command))
    }

    @Test func calendarsIsReachableFromTheKeymapPaletteAndHelp() {
        let keymap = MacKeymap.default
        let chord = KeyChord("l", [.command, .shift])
        #expect(keymap.problems().isEmpty)
        #expect(keymap.command(for: [chord]) == .toggleCalendars)
        let paletteResults = FuzzyMatch.filter(MacCommand.paletteCommands, query: "calendars", label: \.label)
        #expect(paletteResults.first == .toggleCalendars)
        let help = keymap.helpSections().flatMap(\.items).first { $0.command == .toggleCalendars }
        #expect(help?.shortcut == "⇧⌘L")
    }

    @Test func calendarTaskVisibilityHasAnIndependentShortcutAndIsDiscoverable() {
        let keymap = MacKeymap.default
        let chord = KeyChord("t", [.command, .shift])
        #expect(keymap.problems().isEmpty)
        #expect(keymap.command(for: [chord]) == .toggleTasksOnCalendar)
        #expect(keymap.command(for: [KeyChord("t", [.command])]) == .core(.toggleTasks))
        let paletteResults = FuzzyMatch.filter(MacCommand.paletteCommands, query: "tasks on calendar", label: \.label)
        #expect(paletteResults.first == .toggleTasksOnCalendar)
        let help = keymap.helpSections().flatMap(\.items).first { $0.command == .toggleTasksOnCalendar }
        #expect(help?.shortcut == "⇧⌘T")
    }

    @Test func laterIsReachableFromTheKeymapPaletteAndHelp() {
        let keymap = MacKeymap.default
        #expect(keymap.problems().isEmpty)
        #expect(keymap.command(for: [KeyChord("g"), KeyChord("l")]) == .showLater)
        #expect(FuzzyMatch.filter(MacCommand.paletteCommands, query: "later", label: \.label).first == .showLater)
        #expect(keymap.helpSections().flatMap(\.items).first { $0.command == .showLater }?.shortcut == "g l")
    }
}
