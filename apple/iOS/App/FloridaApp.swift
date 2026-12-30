import SwiftUI
import UIKit

/// Entry point of the iOS app. Owns the single `AppModel` for the process and hands it to every
/// view through the environment.
@main
struct FloridaApp: App {
    @UIApplicationDelegateAdaptor(ReaderOrientation.self) private var orientation
    @State private var model = AppModel()

    init() {
        UIDatePicker.appearance().minuteInterval = 15
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if LaunchOptions.demoData && UserDefaults.standard.bool(forKey: "uiShareCapture") {
                ShareCaptureTestHost()
            } else {
                root
            }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        RootView()
            .environment(model)
            .preferredColorScheme(FloridaStyle.captureColorScheme)
    }
}

@MainActor
final class ReaderOrientation: NSObject, UIApplicationDelegate {
    private static var reading = false

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.reading ? .allButUpsideDown : .portrait
    }

    static func setReading(_ reading: Bool) {
        guard Self.reading != reading else { return }
        Self.reading = reading
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            if !reading {
                let orientation: UIInterfaceOrientation
                if #available(iOS 26.0, *) {
                    orientation = scene.effectiveGeometry.interfaceOrientation
                } else {
                    orientation = scene.interfaceOrientation
                }
                if orientation.isLandscape { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
            }
        }
    }
}
