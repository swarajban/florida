import FloridaKit
import SwiftUI

struct EventNotificationNote: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "envelope")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("event-guest-update-note")
    }
}

extension View {
    func eventSaveScope(
        isPresented: Binding<Bool>, restriction: String?, notification: String?,
        save: @escaping (EventWrite.Scope) -> Void
    ) -> some View {
        confirmationDialog("Update repeating event?", isPresented: isPresented, titleVisibility: .visible) {
            Button("This Event") { save(.instance) }
            if restriction == nil {
                Button("All Events") { save(.series) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text([restriction ?? "Apply your changes to this event or the whole series.", notification]
                .compactMap { $0 }.joined(separator: "\n\n"))
        }
    }
}
