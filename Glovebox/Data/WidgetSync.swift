import Foundation
import SwiftData
import WidgetKit

/// Keeps the widgets current: rebuilds the snapshot from the database, writes it to the
/// App Group and asks WidgetKit to redraw. Called wherever a drive is saved, sorted,
/// edited, trashed, restored or deleted, and whenever the app comes to the front.
/// A few thousand drives rebuild in milliseconds, so there is no debouncing to get wrong.
enum WidgetSync {
    static func refresh(_ ctx: ModelContext) {
        let drives = (try? ctx.fetch(FetchDescriptor<Drive>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        let input = drives.map {
            SnapshotDrive(startDate: $0.startDate, endDate: $0.endDate, startName: $0.startName,
                          endName: $0.endName, miles: $0.miles, classification: $0.classificationRaw,
                          value: $0.value)
        }
        WidgetSnapshotStore.write(WidgetSnapshot.build(from: input))
        WidgetCenter.shared.reloadAllTimelines()
    }
}
