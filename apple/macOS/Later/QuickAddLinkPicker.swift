import CoreTransferable
import FloridaKit
import SwiftUI

struct QuickAddLinkPicker: View {
    @Binding var selection: QuickAddLink.Destination
    var offersEvent = false

    var body: some View {
        Picker("Save as", selection: $selection) {
            Text("Later").tag(QuickAddLink.Destination.later)
            Text("Task").tag(QuickAddLink.Destination.task)
            if offersEvent {
                Text("Event").tag(QuickAddLink.Destination.event)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .accessibilityIdentifier("quick-add-link-destination")
    }
}

private struct DroppedLink: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in Self(text: url.absoluteString) })
        ProxyRepresentation(importing: { (text: String) in Self(text: text) })
    }
}

extension View {
    func quickAddLinkDrop(enabled: Bool = true, text: String, update: @escaping (String) -> Void) -> some View {
        dropDestination(for: DroppedLink.self) { items, _ in
            guard enabled, let dropped = items.first, let link = QuickAddLink(in: dropped.text) else { return false }
            if let existing = QuickAddLink(in: text), let range = text.range(of: existing.url) {
                update(text.replacingCharacters(in: range, with: link.url))
            } else {
                let draft = text.trimmingCharacters(in: .whitespacesAndNewlines)
                update([draft, dropped.text.trimmingCharacters(in: .whitespacesAndNewlines)]
                    .filter { !$0.isEmpty }.joined(separator: " "))
            }
            return true
        }
    }
}
