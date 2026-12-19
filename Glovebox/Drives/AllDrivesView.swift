import SwiftUI
import SwiftData

enum DriveFilter: String, CaseIterable, Identifiable {
    case all = "All", business = "Business", personal = "Personal", unsorted = "To sort"
    var id: String { rawValue }
    func matches(_ d: Drive) -> Bool {
        switch self {
        case .all: return true
        case .business: return d.classification == .business
        case .personal: return d.classification == .personal
        case .unsorted: return d.classification == .unsorted
        }
    }
}

/// Every drive, newest first, grouped by day with each day's miles and value pinned on top.
/// Filter by kind, search places, notes, purposes and clients; select drives to join or trash.
struct AllDrivesView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }, sort: \Drive.startDate, order: .reverse)
    private var drives: [Drive]
    @State private var filter: DriveFilter = .all
    @State private var search = ""
    @State private var showAdd = false
    @State private var selecting = false
    @State private var selection = Set<PersistentIdentifier>()
    @State private var askJoin = false
    @Namespace private var zoom

    private var shown: [Drive] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return drives.filter { d in
            guard filter.matches(d) else { return false }
            guard !q.isEmpty else { return true }
            return [d.startName, d.endName, d.notes, d.purpose?.name ?? "", d.client?.name ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    private var days: [DayGroup] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: shown) { cal.startOfDay(for: $0.startDate) }
        return grouped.keys.sorted(by: >).map { DayGroup(day: $0, drives: grouped[$0] ?? []) }
    }

    private var picked: [Drive] { drives.filter { selection.contains($0.persistentModelID) } }

    /// Joining needs 2 or more drives with no other drive between them (in all drives, not just this filter).
    private var canJoin: Bool {
        let positions = drives.enumerated().filter { selection.contains($0.element.persistentModelID) }.map(\.offset)
        return DriveJoin.areConsecutive(positions)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: GBMetric.rowSpacing, pinnedViews: [.sectionHeaders]) {
                Picker("Show", selection: $filter.animation(GBMotion.pick(GBMotion.move, reduce: reduceMotion))) {
                    ForEach(DriveFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.bottom, 4)

                if shown.isEmpty {
                    emptyState.padding(.top, 40)
                }
                ForEach(days) { group in
                    Section {
                        ForEach(group.drives) { d in row(d) }
                    } header: {
                        DayHeader(group: group)
                    }
                }
            }
            .padding(.horizontal, GBMetric.gutter)
            .padding(.bottom, 32)
            .animation(GBMotion.pick(GBMotion.move, reduce: reduceMotion), value: shown.map(\.persistentModelID))
        }
        .asphalt()
        .navigationTitle("All drives")
        .searchable(text: $search, prompt: "Places, notes, clients")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { UndoToolbarButton() }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !drives.isEmpty {
                    Button(selecting ? "Done" : "Select") {
                        withAnimation(GBMotion.tap) {
                            selecting.toggle()
                            selection.removeAll()
                        }
                    }
                }
                if !selecting {
                    Button("Add a drive", systemImage: "plus") { showAdd = true }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting { selectBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .navigationDestination(for: PersistentIdentifier.self) { id in
            DriveDetailView(id: id)
                .navigationTransition(.zoom(sourceID: id, in: zoom))
        }
        .sheet(isPresented: $showAdd) { NavigationStack { DriveEditorView(drive: nil) } }
        .confirmationDialog("Join \(selection.count) drives into one?", isPresented: $askJoin, titleVisibility: .visible) {
            Button("Join") {
                DriveEdits.join(picked, ctx)
                selection.removeAll()
                selecting = false
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Miles add up to \(Fmt.miles(picked.map(\.miles).reduce(0, +))) mi; the route runs from the first start to the last end.")
        }
    }

    @ViewBuilder private func row(_ d: Drive) -> some View {
        if selecting {
            let on = selection.contains(d.persistentModelID)
            DriveCard(drive: d, selected: on) { toggle(d) }
                .sensoryFeedback(.selection, trigger: on)
        } else {
            SwipeToSort(fliesOff: false, onBusiness: { sort(d, .business) }, onPersonal: { sort(d, .personal) }) {
                DriveCard(drive: d, zoom: zoom)
            }
            .contextMenu {
                if d.classification != .business {
                    Button("Business", systemImage: Classification.business.symbol) { sort(d, .business) }
                }
                if d.classification != .personal {
                    Button("Personal", systemImage: Classification.personal.symbol) { sort(d, .personal) }
                }
                Button("Move to Trash", systemImage: "trash", role: .destructive) { trash(d) }
            }
            .accessibilityActions {
                Button("Business") { sort(d, .business) }
                Button("Personal") { sort(d, .personal) }
                Button("Move to Trash") { trash(d) }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if drives.isEmpty {
            ContentUnavailableView("No drives yet", systemImage: "car",
                                   description: Text("Drives show up here once Glovebox records one, or tap + to add one."))
        } else if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else {
            ContentUnavailableView("Nothing here", systemImage: "line.3.horizontal.decrease",
                                   description: Text("No \(filter.rawValue.lowercased()) drives yet."))
        }
    }

    private var selectBar: some View {
        VStack(spacing: 8) {
            if selection.count >= 2, !canJoin {
                Text("Pick drives next to each other, with no other drive in between.")
                    .font(GBType.text(.caption))
                    .foregroundStyle(GB.yellow)
            }
            HStack(spacing: 10) {
                Button {
                    askJoin = true
                } label: {
                    Label(selection.count >= 2 ? "Join \(selection.count) drives" : "Pick 2 or more to join", systemImage: "link")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canJoin)
                Button("Move selected drives to Trash", systemImage: "trash", action: trashPicked)
                    .labelStyle(.iconOnly)
                    .buttonStyle(IconButtonStyle(ink: GB.coral))
                    .disabled(selection.isEmpty)
            }
        }
        .padding(.horizontal, GBMetric.gutter)
        .padding(.vertical, 10)
        .background(GB.night.opacity(0.96))
    }

    private func toggle(_ d: Drive) {
        let id = d.persistentModelID
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    private func sort(_ d: Drive, _ kind: Classification) {
        guard d.classification != kind else { return }
        EditHistory.shared.perform("Sorted as \(kind.label)", [d]) { Store.sort(d, as: kind, in: ctx) }
    }

    private func trash(_ d: Drive) {
        EditHistory.shared.perform("Moved to Trash", [d]) { Store.trash(d, in: ctx) }
    }

    private func trashPicked() {
        let batch = picked
        EditHistory.shared.perform("Moved \(batch.count) to Trash", batch) {
            for d in batch { d.deletedAt = .now }
            try? ctx.save()
            WidgetSync.refresh(ctx)
        }
        selection.removeAll()
    }
}

struct DayGroup: Identifiable {
    let day: Date
    let drives: [Drive]
    var id: Date { day }
    var miles: Double { drives.map(\.miles).reduce(0, +) }
    var value: Double { drives.map(\.value).reduce(0, +) }
}

/// "TUE, DEC 16 · 3 drives" with the day's miles and business value, pinned while scrolling.
private struct DayHeader: View {
    let group: DayGroup

    private var title: String {
        let cal = Calendar.current
        if cal.isDateInToday(group.day) { return "Today" }
        if cal.isDateInYesterday(group.day) { return "Yesterday" }
        return group.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).gbLabel(12, color: GB.fog)
            Text("· \(group.drives.count)").gbLabel(12)
            Spacer(minLength: 8)
            Text("\(Fmt.miles(group.miles)) mi").font(GBType.figure(13)).foregroundStyle(GB.fog)
            if group.value > 0 {
                Text(Fmt.money(group.value)).font(GBType.figure(13)).foregroundStyle(GB.greenInk)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(GB.asphalt)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
