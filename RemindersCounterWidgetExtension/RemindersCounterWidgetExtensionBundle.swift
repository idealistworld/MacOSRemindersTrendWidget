import WidgetKit
import SwiftUI

@main
struct RemindersCounterWidgetExtensionBundle: WidgetBundle {
    var body: some Widget {
        RemindersCounterWidget()   // ← the widget struct from your other file
    }
}
