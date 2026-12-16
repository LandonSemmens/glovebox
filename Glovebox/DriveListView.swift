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

    private var shown: [Drive] {
        drives.filter { mode == .toSort ? $0.classification == .unsorted : filter.matches($0) }
    }

    private var suggested: [Drive] { shown.filter { $0.hasSuggestion } }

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
            if mode == .toSort, !suggested.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Confirm all (\(suggested.count))") {
                        for d in suggested { Store.accept(d, in: ctx) }
                    }
                    .accessibilityLabel("Confirm all \(suggested.count) suggestions")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add a drive")
            }
        }
        .sheet(isPresented: $showAdd) { NavigationStack { DriveEditorView(drive: nil) } }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DriveFilter.allCases) { f in
                    Button { filter = f } label: {
                        Text(f.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(filter == f ? Color.paper : Color.card, in: Capsule())
                            .foregroundStyle(filter == f ? Color.asphalt : Color.paper)
                    }
                }
            }
            .padding(.horizontal).padding(.vertical, 8)
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: mode == .toSort ? "checkmark.circle" : "car").font(.system(size: 40))
                .foregroundStyle(Color.unsortedGrey)
            Text(mode == .toSort ? "Nothing to sort" : "No drives yet").font(.display(20))
            Text(mode == .toSort ? "Every drive has a purpose." : "Tap + to add one, or load sample drives in Settings.")
                .font(.subheadline).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var list: some View {
        List {
            ForEach(days, id: \.day) { group in
                Section {
                    ForEach(group.drives) { d in
                        NavigationLink { DriveEditorView(drive: d) } label: { DriveRow(drive: d) }
                            .listRowBackground(Color.card)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if d.hasSuggestion {
                                    Button { Store.accept(d, in: ctx) } label: { Label("Confirm", systemImage: "checkmark") }
                                        .tint((Classification(rawValue: d.suggestedClassificationRaw) ?? .business).color)
                                }
                                Button { Store.sort(d, as: .business, in: ctx) } label: { Label("Business", systemImage: "briefcase") }
                                    .tint(.business)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button { Store.sort(d, as: .personal, in: ctx) } label: { Label("Personal", systemImage: "person") }
                                    .tint(.personal)
                                Button(role: .destructive) { Store.trash(d, in: ctx) } label: { Label("Trash", systemImage: "trash") }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let c = drive.route?.coordinates, c.count >= 4 {
                RouteMapView(coordinates: c, height: 110)
            }
            summary
            if drive.hasSuggestion { SuggestionBar(drive: drive) }
        }
    }

    private var detail: String {
        var parts = [drive.startDate.formatted(date: .omitted, time: .shortened), drive.purpose?.name ?? drive.classification.label]
        if let c = drive.client { parts.append(c.name) }
        if drive.autoSorted, !drive.suggestionReason.isEmpty { parts.append("Auto: \(drive.suggestionReason)") }
        return parts.joined(separator: " · ")
    }

    private var summary: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(drive.classification.color).frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(drive.startName.isEmpty ? "Start" : drive.startName) → \(drive.endName.isEmpty ? "End" : drive.endName)")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(detail)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Fmt.miles(drive.miles)) mi").font(.display(18))
                if drive.classification == .business {
                    Text(Fmt.money(drive.value)).font(.caption).foregroundStyle(Color.businessBright)
                }
            }
        }
        .padding(.vertical, 4)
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
            Button { Store.accept(drive, in: ctx) } label: {
                Text("Confirm")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(kind.color, in: Capsule())
                    .foregroundStyle(Color.asphalt)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Confirm \(title), \(drive.suggestionReason)")
        }
        .padding(8)
        .background(Color.asphalt.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }
}
