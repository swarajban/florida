import AppKit
import FloridaKit
import SwiftUI

@main
struct FloridaMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #if DEBUG
    @State private var didOpenMenuBarTestHost = false
    #endif

    static let mainWindowID = "main"

    var body: some Scene {
        mainWindow

        Settings {
            SettingsView()
                .environment(appDelegate.model)
                .preferredColorScheme(FloridaStyle.captureColorScheme)
        }

        // Replaces a separate date / next-meeting menu bar app, so it is always there.
        MenuBarExtra {
            MenuBarPopoverView()
                .environment(appDelegate.model)
        } label: {
            MenuBarLabel()
                .environment(appDelegate.model)
        }
        .menuBarExtraStyle(.window)

        #if DEBUG
        Window("Menu Bar Preview", id: "menu-bar-test-host") {
            MenuBarPopoverView()
                .environment(appDelegate.model)
                .preferredColorScheme(FloridaStyle.captureColorScheme)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        #endif
    }

    private var mainWindow: some Scene {
        WindowGroup("Florida", id: Self.mainWindowID) {
            RootView()
                .environment(appDelegate.model)
                .preferredColorScheme(FloridaStyle.captureColorScheme)
                .background(MainWindowBoundsView().allowsHitTesting(false))
                #if DEBUG
                .modifier(MenuBarTestHostLauncher(didOpen: $didOpenMenuBarTestHost))
                #endif
        }
        .defaultSize(width: MainWindowBoundsView.defaultContentSize.width, height: MainWindowBoundsView.defaultContentSize.height)
        .commands {
            AppCommands(model: appDelegate.model)
        }
    }
}

#if DEBUG
private struct MenuBarTestHostLauncher: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @Binding var didOpen: Bool

    func body(content: Content) -> some View {
        content.task {
            guard UserDefaults.standard.bool(forKey: "demoData"),
                  UserDefaults.standard.bool(forKey: "uiMenuBarFixture"),
                  !didOpen else { return }
            didOpen = true
            openWindow(id: "menu-bar-test-host")
        }
    }
}
#endif

/// Owns the model so it (and its change stream and periodic sync) lives as long as the app,
/// not as long as a window: ⌘W closes the window and the app keeps running; clicking the Dock
/// icon opens a new window on the same model.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Lazy so it is created on the main actor at first use rather than in the inherited
    /// `NSObject.init`, which is not main-actor isolated.
    private(set) lazy var model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        DiagnosticsRecorder.shared.record("mac.screen", "appActivated")
        model.database?.refreshExternalChanges()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// True lets SwiftUI do its default on a Dock click with no window open: open a new one.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        true
    }
}
