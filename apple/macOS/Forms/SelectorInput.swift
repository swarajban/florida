import AppKit
import SwiftUI

struct SelectorInput: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let identifier: String
    let command: (String) -> Bool
    var isPaletteInput = false
    var caretUTF16: Int?
    var caretRevision: Int?
    var selectionChanged: ((String, NSRange, CGRect) -> Void)?
    var manualFocus: ManualFocus?
    var onKeyDown: ((NSEvent) -> Bool)?

    @MainActor
    final class ManualFocus {
        weak var view: NSView?

        func activate(inserting text: String = "") -> Bool {
            guard let view, let window = view.window, window.makeFirstResponder(view) else { return false }
            if !text.isEmpty {
                guard let editor = (view as? NSTextField)?.currentEditor() as? NSTextView else { return false }
                editor.insertText(text, replacementRange: editor.selectedRange())
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> SelectorTextField {
        let field = SelectorTextField()
        field.placeholderString = placeholder
        field.setAccessibilityIdentifier(identifier)
        field.delegate = context.coordinator
        field.bezelStyle = .roundedBezel
        field.font = .systemFont(ofSize: 14)
        field.isPaletteInput = isPaletteInput
        field.autofocus = manualFocus == nil
        field.onKeyDown = onKeyDown
        manualFocus?.view = field
        if isPaletteInput {
            field.isBezeled = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.font = .systemFont(ofSize: 17)
            field.usesSingleLineMode = true
            field.cell?.isScrollable = true
        }
        return field
    }

    func updateNSView(_ field: SelectorTextField, context: Context) {
        context.coordinator.parent = self
        field.onKeyDown = onKeyDown
        context.coordinator.isUpdating = true
        defer { context.coordinator.isUpdating = false }
        field.placeholderString = placeholder
        if field.stringValue != text, onKeyDown == nil || field.currentEditor() == nil {
            field.stringValue = text
        }
        if let caretRevision, caretRevision != context.coordinator.appliedCaretRevision {
            context.coordinator.appliedCaretRevision = caretRevision
            if let editor = field.currentEditor() as? NSTextView, let caretUTF16 {
                editor.setSelectedRange(NSRange(location: max(0, min(caretUTF16, (text as NSString).length)), length: 0))
            }
        }
    }

    static func isEditing(in window: NSWindow) -> Bool {
        if SelectorWindowHost.counts[ObjectIdentifier(window), default: 0] > 0 { return true }
        let field = window.firstResponder as? SelectorTextField
            ?? (window.firstResponder as? NSTextView)?.delegate as? SelectorTextField
        return field?.isPaletteInput == false
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SelectorInput
        var appliedCaretRevision: Int?
        var isUpdating = false

        init(_ parent: SelectorInput) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let editor = parent.onKeyDown != nil ? field.currentEditor() as? NSTextView : nil
            parent.text = editor?.string ?? field.stringValue
            if !isUpdating { reportSelection(field) }
            scheduleSelectionReport(field)
        }

        func controlTextDidBeginEditing(_ notification: Notification) {
            guard parent.selectionChanged != nil,
                  let field = notification.object as? NSTextField,
                  let editor = field.currentEditor() as? NSTextView else { return }
            NotificationCenter.default.removeObserver(self, name: NSTextView.didChangeSelectionNotification, object: nil)
            NotificationCenter.default.addObserver(
                self, selector: #selector(selectionDidChange(_:)),
                name: NSTextView.didChangeSelectionNotification, object: editor)
            scheduleSelectionReport(field)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            NotificationCenter.default.removeObserver(self, name: NSTextView.didChangeSelectionNotification, object: nil)
        }

        @objc private func selectionDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView,
                  let field = (editor.delegate as? AnyObject) as? NSTextField else { return }
            if !isUpdating { reportSelection(field) }
            scheduleSelectionReport(field)
        }

        private func scheduleSelectionReport(_ field: NSTextField) {
            DispatchQueue.main.async { [weak self, weak field] in
                guard let self, let field else { return }
                reportSelection(field)
            }
        }

        private func reportSelection(_ field: NSTextField) {
            guard let callback = parent.selectionChanged,
                  let editor = field.currentEditor() as? NSTextView,
                  let window = field.window, !editor.hasMarkedText() else { return }
            let selection = editor.selectedRange()
            let screenRect = editor.firstRect(forCharacterRange: NSRange(location: selection.location, length: 0), actualRange: nil)
            let rect = field.convert(window.convertFromScreen(screenRect), from: nil)
            let y = field.isFlipped ? rect.maxY : field.bounds.maxY - rect.minY
            callback(editor.string, selection, CGRect(x: rect.minX, y: y, width: rect.width, height: rect.height))
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            return parent.command(NSStringFromSelector(commandSelector))
        }
    }
}

struct SelectorWindowGuard: NSViewRepresentable {
    func makeNSView(context: Context) -> SelectorWindowHost { SelectorWindowHost() }
    func updateNSView(_ view: SelectorWindowHost, context: Context) {}
}

@MainActor
final class SelectorOrigin {
    weak var window: NSWindow?
    weak var view: NSView?

    func reveal() {
        guard let view else { return }
        _ = view.scrollToVisible(view.bounds)
    }

    static func dismissalPoint(in window: NSWindow?) -> NSPoint? {
        guard let window, let event = NSApp.currentEvent, event.window === window,
              [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp].contains(event.type) else { return nil }
        return event.locationInWindow
    }

    static func finishDismissal(in window: NSWindow?, preservingFocusAt point: NSPoint?, onDismiss: () -> Void) async {
        await Task.yield()
        if let point, let editor = window?.firstResponder as? NSTextView, editor.isEditable,
           !((editor.delegate as? AnyObject) is SelectorTextField), let content = window?.contentView {
            var hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
            while let view = hit {
                if view === editor || (view as? NSTextField)?.currentEditor() === editor { return }
                hit = view.superview
            }
        }
        window?.makeFirstResponder(nil)
        onDismiss()
    }
}

struct SelectorOriginView: NSViewRepresentable {
    let origin: SelectorOrigin

    func makeNSView(context: Context) -> SelectorOriginHost {
        let view = SelectorOriginHost()
        view.origin = origin
        return view
    }

    func updateNSView(_ view: SelectorOriginHost, context: Context) {}
}

final class SelectorOriginHost: NSView {
    var origin: SelectorOrigin?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        origin?.window = window
        origin?.view = window == nil ? nil : self
    }
}

final class SelectorWindowHost: NSView {
    static var counts: [ObjectIdentifier: Int] = [:]
    private weak var registeredWindow: NSWindow?

    static func register(_ window: NSWindow) {
        counts[ObjectIdentifier(window), default: 0] += 1
    }

    static func unregister(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        counts[id, default: 1] -= 1
        if counts[id] == 0 { counts[id] = nil }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let registeredWindow {
            Self.unregister(registeredWindow)
        }
        registeredWindow = window
        if let window { Self.register(window) }
    }
}

final class SelectorTextField: NSTextField {
    var isPaletteInput = false
    var autofocus = true
    var onKeyDown: ((NSEvent) -> Bool)?
    private var keyMonitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if window != nil, onKeyDown != nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let handled = MainActor.assumeIsolated {
                    guard let self, let window = self.window,
                          window.isKeyWindow || event.window === window || event.window === window.parent else { return false }
                    if let editor = window.firstResponder as? NSTextView {
                        guard (editor.delegate as? SelectorTextField) === self, !editor.hasMarkedText() else { return false }
                    } else {
                        guard window.firstResponder === self else { return false }
                    }
                    return self.onKeyDown?(event) ?? false
                }
                return handled ? nil : event
            }
        }
        guard autofocus, window != nil else { return }
        Task { @MainActor [weak self] in
            guard let self, let window else { return }
            window.makeFirstResponder(self)
            if self.onKeyDown != nil, self.currentEditor() == nil {
                self.selectText(nil)
            }
            if self.isPaletteInput, let editor = self.currentEditor() as? NSTextView {
                editor.setSelectedRange(NSRange(location: (self.stringValue as NSString).length, length: 0))
            }
        }
    }
}
