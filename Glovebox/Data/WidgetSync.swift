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
        let now = Date.now
        // Only the last drive's route goes to the widgets; loading every route would be slow.
        let last = drives.filter { $0.endDate <= now }.max { $0.startDate < $1.startDate }
        let lastRoute = last?.route?.coordinates ?? []
        let input = drives.map {
            SnapshotDrive(startDate: $0.startDate, endDate: $0.endDate, startName: $0.startName,
                          endName: $0.endName, miles: $0.miles, classification: $0.classificationRaw,
                          value: $0.value, route: $0 === last ? lastRoute : [])
        }
        let snapshot = WidgetSnapshot.build(from: input, now: now)
        WidgetSnapshotStore.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        DailyNudge.reschedule(count: snapshot.unsortedCount, value: snapshot.unsortedValue ?? 0, now: now)

        if let last, lastRoute.count >= 4, WidgetMapStore.savedDriveStart() != last.startDate {
            let start = last.startDate
            Task { @MainActor in
                guard let shot = await RouteSnapshots.shot(lastRoute, size: WidgetMapStore.size),
                      let png = shot.image.pngData() else { return }
                WidgetMapStore.write(png: png, points: shot.points, driveStart: start)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
}
