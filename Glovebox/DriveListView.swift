import SwiftUI
import SwiftData

enum ListMode { case toSort, all }

enum DriveFilter: String, CaseIterable, Identifiable {
    case all = "All", business = "Business", personal = "Personal", unsorted = "Unsorted"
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

struct DriveListView: View {
    let mode: ListMode
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }, sort: \Drive.startDate, order: .reverse)
    private var drives: [Drive]
    @State private var filter: DriveFilter = .all
    @State private var showAdd = false
    @State private var selecting = false
    @State private var selection = Set<PersistentIdentifier>()
    @State private var askJoin = false

    private var shown: [Drive] {
        drives.filter { mode == .toSort ? $0.classification == .unsorted : filter.matches($0) }
    }

    private var suggested: [Drive] { shown.filter { $0.hasSuggestion } }

    private var picked: [Drive] { drives.filter { selection.contains($0.persistentModelID) } }

    /// Joining needs 2 or more drives with no other drive between them (in all drives, not just this tab).
    private var canJoin: Bool {
        let positions = drives.enumerated().filter { selection.contains($0.element.persistentModelID) }.map(\.offset)
        return DriveJoin.areConsecutive(positions)
    }

    private var days: [(day: Date, drives: [Drive])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: shown) { cal.startOfDay(for: $0.startDate) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TrackingBanner()
            if mode == .all { chips }
            if shown.isEmpty { empty } else { list }
        }
        .background(Color.asphalt)
        .navigationTitle(mode == .toSort ? "To sort" : "All drives")
        .toolbar {
            if mode == .toSort, !suggested.isEmpty, !selecting {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Confirm all (\(suggested.count))") {
                        let batch = suggested
                        EditHistory.shared.perform("Confirmed \(batch.count) suggestions", batch) {
                            for d in batch { Store.accept(d, in: ctx) }
                        }
                    }
                    .accessibilityLabel("Confirm all \(suggested.count) suggestions")
                }
            }
            ToolbarItem(placement: .topBarLeading) { UndoToolbarButton() }
            if !shown.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "Done" : "Select") {
                        selecting.toggle()
                        selection.removeAll()
                    }
                }
            }
            if !selecting {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add a drive")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { if selecting { joinBar } }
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

    private var joinBar: some View {
        VStack(spacing: 6) {
            if selection.count >= 2, !canJoin {
                Text("Pick drives next to each other, with no other drive in between.")
                    .font(.caption).foregroundStyle(Color.personal)
            }
            HStack(spacing: 12) {
                Button {
                    askJoin = true
                } label: {
                    Label(selection.count >= 2 ? "Join \(selection.count) drives" : "Pick 2 or more to join", systemImage: "link")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canJoin)
                Button(role: .destructive) {
                    let batch = picked
                    EditHistory.shared.perform("Moved \(batch.count) to Trash", batch) {
                        for d in batch { d.deletedAt = .now }
                        try? ctx.save()
                        WidgetSync.refresh(ctx)
                    }
                    selection.removeAll()
                } label: { Image(systemName: "trash") }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)
                .accessibilityLabel("Move selected drives to Trash")
            }
        }
        .padding(.horizontal).padding(.vertical, 10)
        .background(.bar)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DriveFilter.allCases) { f in
                    Button { filter = f } label: {
                        Text(f.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(filter == f ? Color.paper : Color.card, in: Capsule())
                            .foregroundStyle(filter == f ? Color.asphalt : Color.paper)
                    }
                    .accessibilityAddTraits(filter == f ? .isSelected : [])
                    .accessibilityLabel("\(f.rawValue) drives")
                }
            }
            .padding(.horizontal).padding(.vertical, 8)
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: mode == .toSort ? "checkmark.circle" : "car").font(.system(size: 40))
                .foregroundStyle(Color.unsortedGrey).accessibilityHidden(true)
            Text(mode == .toSort ? "Nothing to sort" : "No drives yet").font(.display(20))
            Text(mode == .toSort ? "Every drive has a purpose." : "Tap + to add one, or load sample drives in Settings.")
                .font(.subheadline).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var list: some View {
        if selecting {
            List(selection: $selection) {
                ForEach(days, id: \.day) { group in
                    Section {
                        ForEach(group.drives) { d in
                            DriveRow(drive: d).listRowBackground(Color.card)
                        }
                    } header: {
                        Text(group.day.formatted(.dateTime.weekday(.wide).month().day()))
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .asphalt()
        } else {
            plainList
        }
    }

    private var plainList: some View {
        List {
            ForEach(days, id: \.day) { group in
                Section {
                    ForEach(group.drives) { d in
                        NavigationLink { DriveEditorView(drive: d) } label: { DriveRow(drive: d) }
                            .listRowBackground(Color.card)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if d.hasSuggestion {
                                    Button {
                                        EditHistory.shared.perform("Confirmed suggestion", [d]) { Store.accept(d, in: ctx) }
                                    } label: { Label("Confirm", systemImage: "checkmark") }
                                        .tint((Classification(rawValue: d.suggestedClassificationRaw) ?? .business).color)
                                }
                                Button {
                                    EditHistory.shared.perform("Sorted as Business", [d]) { Store.sort(d, as: .business, in: ctx) }
                                } label: { Label("Business", systemImage: "briefcase") }
                                    .tint(.business)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button {
                                    EditHistory.shared.perform("Sorted as Personal", [d]) { Store.sort(d, as: .personal, in: ctx) }
                                } label: { Label("Personal", systemImage: "person") }
                                    .tint(.personal)
                                Button(role: .destructive) {
                                    EditHistory.shared.perform("Moved to Trash", [d]) { Store.trash(d, in: ctx) }
                                } label: { Label("Trash", systemImage: "trash") }
                            }
                    }
                } header: {
                    Text(group.day.formatted(.dateTime.weekday(.wide).month().day()))
                }
            }
        }
        .asphalt()
    }
}

struct DriveRow: View {
    let drive: Drive
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let c = drive.route?.coordinates, c.count >= 4 {
                RouteMapView(coordinates: c, height: 110,
                             label: "Map of the route from \(drive.startName.isEmpty ? "the start" : drive.startName) to \(drive.endName.isEmpty ? "the end" : drive.endName)")
            }
            summary
            if drive.hasSuggestion { SuggestionBar(drive: drive) }
        }
    }

    private var detail: String {
        var parts = [drive.startDate.formatted(date: .omitted, time: .shortened), drive.purpose?.name ?? drive.classification.label]
        if let c = drive.client { parts.append(c.name) }
        if drive.roundTrip { parts.append("Round trip") }
        let spent = drive.expenseTotals.totalCents
        if spent > 0 { parts.append("Expenses \(ReportFormat.money(cents: spent))") }
        if drive.autoSorted, !drive.suggestionReason.isEmpty { parts.append("Auto: \(drive.suggestionReason)") }
        return parts.joined(separator: " · ")
    }

    private var big: Bool { typeSize.isAccessibilitySize }

    private var title: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(drive.startName.isEmpty ? "Start" : drive.startName) → \(drive.endName.isEmpty ? "End" : drive.endName)")
                .font(.subheadline.weight(.semibold)).lineLimit(big ? 4 : 1)
            Text(detail)
                .font(.caption).foregroundStyle(.secondary).lineLimit(big ? 6 : 2)
        }
    }

    private var figures: some View {
        VStack(alignment: big ? .leading : .trailing, spacing: 2) {
            Text("\(Fmt.miles(drive.miles)) mi").font(.display(18))
            if drive.classification == .business {
                Text(Fmt.money(drive.value)).font(.caption).foregroundStyle(Color.businessBright)
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(drive.classification.color).frame(width: 4)
                .accessibilityHidden(true)
            if big {
                VStack(alignment: .leading, spacing: 6) { title; figures }
            } else {
                title
                Spacer()
                figures
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// What the rules propose for an unsorted drive, and why. One tap on Confirm applies it.
struct SuggestionBar: View {
    let drive: Drive
    @Environment(\.modelContext) private var ctx

    private var kind: Classification { Classification(rawValue: drive.suggestedClassificationRaw) ?? .business }

    private var title: String {
        var t = kind.label
        if !drive.suggestedPurposeName.isEmpty, drive.suggestedPurposeName != kind.label { t += ": \(drive.suggestedPurposeName)" }
        if !drive.suggestedClientName.isEmpty { t += " · \(drive.suggestedClientName)" }
        return t
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(kind.color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold)).lineLimit(1)
                Text(drive.suggestionReason).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button {
                EditHistory.shared.perform("Confirmed suggestion", [drive]) { Store.accept(drive, in: ctx) }
            } label: {
                Text("Confirm")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(kind.color, in: Capsule())
                    .foregroundStyle(Color.asphalt)
                    .contentShape(Capsule())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Confirm \(title), \(drive.suggestionReason)")
        }
        .padding(8)
        .background(Color.asphalt.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }
}
