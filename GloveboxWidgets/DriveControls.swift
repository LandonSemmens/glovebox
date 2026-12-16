import AppIntents
import SwiftUI
import WidgetKit

/// Control Center (and Lock Screen / Action button) controls. They run the same App Intents
/// as the Live Activity buttons and Shortcuts, so the drive logic stays in one place.
struct StartDriveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "GloveboxStartDriveControl") {
            ControlWidgetButton(action: StartDriveIntent()) {
                Label("Start drive", systemImage: "car.fill")
            }
        }
        .displayName("Start drive")
        .description("Starts recording a drive right now.")
    }
}

struct EndDriveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "GloveboxEndDriveControl") {
            ControlWidgetButton(action: EndDriveIntent()) {
                Label("End drive", systemImage: "flag.checkered")
            }
        }
        .displayName("End drive")
        .description("Ends the drive being recorded and saves it.")
    }
}
