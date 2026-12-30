import SwiftUI
import WidgetKit

/// The widget extension's entry point. Widgets never talk to the server.
@main
struct FloridaWidgets: WidgetBundle {
    var body: some Widget {
        UpNextWidget()
        TodayWidget()
        TasksWidget()
        QuotesWidget()
    }
}
