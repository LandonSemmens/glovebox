import SwiftUI
import WidgetKit

@main
struct GloveboxWidgetBundle: WidgetBundle {
    var body: some Widget {
        HomeSummaryWidget()
        LockSummaryWidget()
        StartDriveControl()
        EndDriveControl()
        DriveLiveActivity()
    }
}
