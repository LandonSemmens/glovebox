import SwiftUI
import SwiftData

/// Drives you deleted, kept for 30 days. Tap one to put it back or delete it for good.
struct TrashView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<Drive> { $0.deletedAt != nil }, sort: \Drive.deletedAt, order: .reverse)
    private var trashed: [Drive]
    @State private var chosen: Drive?
    @State private var askEmpty = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: GBMetric.rowSpacing) {
                if trashed.isEmpty {
                    ContentUnavailableView("Trash is empty", systemImage: "trash",
                                           description: Text("Deleted drives stay here for 30 days."))
                        .padding(.top, 60)
                } else {
                    SettingsFooter("Drives here are deleted for good 30 days after you trash them.")
                    ForEach(trashed) { d in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(daysLeft(d)).gbLabel(11)
                            DriveCard(drive: d) { chosen = d }
                        }
                        .contextMenu {
                            Button("Put back", systemImage: "arrow.uturn.backward") { restore(d) }
                            Button("Delete for good", systemImage: "trash", role: .destructive) { erase(d) }
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                }
            }
            .padding(.horizontal, GBMetric.gutter)
            .padding(.bottom, 32)
            .animation(GBMotion.pick(GBMotion.move, reduce: reduceMotion), value: trashed.map(\.persistentModelID))
        }
        .asphalt()
        .navigationTitle("Trash")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !trashed.isEmpty {
                Button("Empty", role: .destructive) { askEmpty = true }
            }
        }
        .confirmationDialog("This drive", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } })) {
            if let d = chosen {
                Button("Put back") { restore(d) }
                Button("Delete for good", role: .destructive) { erase(d) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(trashed.count) drives for good?", isPresented: $askEmpty, titleVisibility: .visible) {
            Button("Delete \(trashed.count) drives", role: .destructive) {
                EditHistory.shared.clear()
                for d in trashed { ctx.delete(d) }
                try? ctx.save()
                WidgetSync.refresh(ctx)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    private func daysLeft(_ d: Drive) -> String {
        guard let when = d.deletedAt,
              let end = Calendar.current.date(byAdding: .day, value: 30, to: when) else { return "" }
        let n = max(0, Calendar.current.dateComponents([.day], from: .now, to: end).day ?? 0)
        return n == 1 ? "1 day left" : "\(n) days left"
    }

    private func restore(_ d: Drive) {
        d.deletedAt = nil
        try? ctx.save()
        WidgetSync.refresh(ctx)
    }

    private func erase(_ d: Drive) {
        EditHistory.shared.clear()
        ctx.delete(d)
        try? ctx.save()
        WidgetSync.refresh(ctx)
    }
}
