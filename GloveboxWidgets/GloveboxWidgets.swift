import SwiftUI
import WidgetKit

@main
struct GloveboxWidgetBundle: WidgetBundle {
    var body: some Widget {
        HomeSummaryWidget()
        ToSortWidget()
        WeekWidget()
        YearWidget()
        LastDriveWidget()
        LockSummaryWidget()
        LockYearWidget()
        StartDriveControl()
        EndDriveControl()
        DriveLiveActivity()
    }
}
