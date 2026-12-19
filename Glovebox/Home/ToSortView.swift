import SwiftUI
import SwiftData

/// Home: the month so far, the drive being recorded, and the drives waiting for a purpose.
/// Swipe a card right for Business, left for Personal; tap it to open the drive.
struct ToSortView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }, sort: \Drive.startDate, order: .reverse)
    private var drives: [Drive]
    @ObservedObject private var tracker = DriveTracker.shared
    @State private var month = MonthKey(containing: .now)
    @State private var showAdd = false
    @State private var showReports = false
    @Namespace private var zoom

    private var unsorted: [Drive] { drives.filter { $0.classification == .unsorted } }
    private var suggested: [Drive] { unsorted.filter(\.hasSuggestion) }
    private var isCurrent: Bool { month == MonthKey(containing: .now) }

    private var totals: ReportTotals {
        MileageReport.build(drives: drives.map(\.logDrive), range: .month(month), scope: .all).totals
    }

    /// Months that have drives, newest first, always including this one.
    private var months: [MonthKey] {
        var set = Set(drives.map { MonthKey(containing: $0.startDate) })
        set.insert(MonthKey(containing: .now))
        return set.sorted(by: >).prefix(24).map { $0 }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: GBMetric.rowSpacing) {
                MonthHero(totals: totals, isCurrentMonth: isCurrent)
                    .padding(.top, 4)
                    .padding(.bottom, 12)

                if tracker.phase == .driving {
                    LiveDriveCard()
                        .transition(.asymmetric(insertion: .scale(scale: 0.94, anchor: .top).combined(with: .opacity),
                                                removal: .opacity))
                }
                TrackingIssueBanner()
                AutoSortReceipt(drives: drives)

                if unsorted.isEmpty {
                    AllSortedState(hasAnyDrives: !drives.isEmpty) { showAdd = true }
                        .padding(.top, 8)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    SectionLabel(title: "To sort · \(unsorted.count)", detail: "← personal · business →")
                        .padding(.top, 10)
                        .contentTransition(.numericText(value: Double(unsorted.count)))
                    if suggested.count > 1 {
                        ConfirmAllButton(drives: suggested)
                    }
                    ForEach(DayGroup.split(unsorted)) { group in
                        if unsorted.count > 1 {
                            DayHeader(group: group)
                        }
                        ForEach(group.drives) { d in
                            card(d)
                        }
                    }
                }
            }
            .padding(.horizontal, GBMetric.gutter)
            .padding(.bottom, 32)
            .animation(GBMotion.pick(GBMotion.move, reduce: reduceMotion), value: unsorted.map(\.persistentModelID))
            .animation(GBMotion.pick(GBMotion.arrive, reduce: reduceMotion), value: tracker.phase == .driving)
        }
        .asphalt()
        .navigationTitle(isCurrent ? month.firstDay.formatted(.dateTime.month(.wide))
                                   : month.firstDay.formatted(.dateTime.month(.wide).year()))
        .toolbarTitleMenu {
            ForEach(months, id: \.self) { m in
                Button(m.firstDay.formatted(.dateTime.month(.wide).year())) {
                    withAnimation(GBMotion.move) { month = m }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { UndoToolbarButton() }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Export report", systemImage: "square.and.arrow.up") { showReports = true }
                Button("Add a drive", systemImage: "plus") { showAdd = true }
            }
        }
        .navigationDestination(for: PersistentIdentifier.self) { id in
            DriveDetailView(id: id)
                .navigationTransition(.zoom(sourceID: id, in: zoom))
        }
        .sheet(isPresented: $showAdd) { NavigationStack { DriveEditorView(drive: nil) } }
        .sheet(isPresented: $showReports) { NavigationStack { ReportsView() } }
    }

    private func card(_ d: Drive) -> some View {
        SwipeToSort(onBusiness: { sort(d, .business) }, onPersonal: { sort(d, .personal) }) {
            DriveCard(drive: d, showsKind: false, zoom: zoom)
        }
        .contextMenu {
            Button("Business", systemImage: Classification.business.symbol) { sort(d, .business) }
            Button("Personal", systemImage: Classification.personal.symbol) { sort(d, .personal) }
            Button("Move to Trash", systemImage: "trash", role: .destructive) { trash(d) }
        }
        .accessibilityActions {
            Button("Business") { sort(d, .business) }
            Button("Personal") { sort(d, .personal) }
            Button("Move to Trash") { trash(d) }
        }
        .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.92))))
    }

    private func sort(_ d: Drive, _ kind: Classification) {
        EditHistory.shared.perform("Sorted as \(kind.label)", [d]) { Store.sort(d, as: kind, in: ctx) }
    }

    private func trash(_ d: Drive) {
        EditHistory.shared.perform("Moved to Trash", [d]) { Store.trash(d, in: ctx) }
    }
}

extension MonthKey {
    /// Noon on the first of the month (safe from time-zone edges when formatting).
    var firstDay: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: 1, hour: 12)) ?? .now
    }
}
