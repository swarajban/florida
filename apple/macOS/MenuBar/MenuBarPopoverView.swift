import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var host = MenuBarPopoverHost()

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            MenuBarAgendaView(showMainWindow: showMainWindow)
            MenuBarMonthView { day in
                model.goTo(day: day)
                host.view?.window?.close()
                showMainWindow()
            }
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(width: 1)
                .offset(x: MenuBarAgendaView.width)
                .allowsHitTesting(false)
        }
        .background(MenuBarPopoverHostProbe(host: host).allowsHitTesting(false))
    }

    private func showMainWindow() {
        NSApplication.shared.activate()
        if let window = model.mainWindow, window.isVisible || window.isMiniaturized {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: FloridaMacApp.mainWindowID)
        }
    }
}

@MainActor
private final class MenuBarPopoverHost {
    weak var view: NSView?
}

private struct MenuBarPopoverHostProbe: NSViewRepresentable {
    let host: MenuBarPopoverHost

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        host.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
