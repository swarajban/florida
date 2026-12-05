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
            guard enabled, let item = items.first, let updated = QuickAddLink.insertingDrop(item.text, into: text)
            else { return false }
            update(updated)
            return true
        }
    }
}
