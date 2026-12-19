import Foundation
import SwiftData

/// Sorting from outside a drive's card: a notification button, a widget button, a day's
/// header. Every change is recorded so Undo (and shake to undo) can take it back.
@MainActor
enum QuickSort {
    /// The drive that started at `start` (to the second), if it still exists.
    static func drive(startedAt start: Date, _ ctx: ModelContext) -> Drive? {
        let lo = start.addingTimeInterval(-1), hi = start.addingTimeInterval(1)
        var fd = FetchDescriptor<Drive>(predicate: #Predicate { $0.deletedAt == nil && $0.startDate >= lo && $0.startDate <= hi })
        fd.fetchLimit = 1
        return (try? ctx.fetch(fd))?.first
    }

    static func sort(startedAt start: Date, as kind: Classification) {
        let ctx = Database.container.mainContext
        guard let d = drive(startedAt: start, ctx), d.classification != kind else { return }
        EditHistory.shared.perform("Sorted as \(kind.label)", [d]) { Store.sort(d, as: kind, in: ctx) }
    }

    /// Sorts every unsorted drive in `drives` the same way.
    static func sort(_ drives: [Drive], as kind: Classification, _ ctx: ModelContext) {
        let batch = drives.filter { $0.classification == .unsorted }
        guard !batch.isEmpty else { return }
        let label = batch.count == 1 ? "Sorted as \(kind.label)" : "Sorted \(batch.count) as \(kind.label)"
        EditHistory.shared.perform(label, batch) {
            for d in batch { Store.sort(d, as: kind, in: ctx) }
        }
    }

    /// Takes the suggestion on every drive in `drives` that has one.
    static func confirm(_ drives: [Drive], _ ctx: ModelContext) {
        let batch = drives.filter(\.hasSuggestion)
        guard !batch.isEmpty else { return }
        let label = batch.count == 1 ? "Confirmed suggestion" : "Confirmed \(batch.count) suggestions"
        EditHistory.shared.perform(label, batch) {
            for d in batch { Store.accept(d, in: ctx) }
        }
    }

    /// Sends drives the rules sorted back to To sort.
    static func unsort(_ drives: [Drive], _ ctx: ModelContext) {
        guard !drives.isEmpty else { return }
        let label = drives.count == 1 ? "Back to To sort" : "\(drives.count) back to To sort"
        EditHistory.shared.perform(label, drives) {
            for d in drives { Store.unsort(d, in: ctx) }
        }
    }
}
