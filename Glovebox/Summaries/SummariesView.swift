import SwiftUI
import SwiftData

enum SummarySpan: String, CaseIterable, Identifiable {
    case weeks = "12 weeks", months = "12 months"
    var id: String { rawValue }
    var granularity: SummaryGranularity { self == .weeks ? .week : .month }
    var unitName: String { self == .weeks ? "week" : "month" }
}

/// The year so far, this month against last, miles and value over 12 weeks or months,
/// how the miles split, and which purposes they went to.
struct SummariesView: View {
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }) private var drives: [Drive]
    @State private var span: SummarySpan = .months
    @State private var showReports = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let logs = drives.map(\.logDrive)
        let now = Date.now
        let thisMonth = MonthKey(containing: now)
        let year = MileageReport.build(drives: logs, range: .year(thisMonth.year), scope: .all).totals
        let current = MileageReport.build(drives: logs, range: .month(thisMonth), scope: .all).totals
        let previous = MileageReport.build(drives: logs, range: .month(thisMonth.adding(-1)), scope: .all).totals
        let buckets = Summary.buckets(logs, by: span.granularity, count: 12)
        let window = Summary.total(buckets)
        let purposes = Array(Summary.milesByPurpose(logs, in: ReportRange(start: window.start, end: window.end)).prefix(6))

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                YearHero(year: thisMonth.year, totals: year)

                HStack(spacing: 10) {
                    MonthCompareCard(title: thisMonth.firstDay.formatted(.dateTime.month(.wide)), totals: current,
                                     against: previous, isCurrent: true)
                    MonthCompareCard(title: thisMonth.adding(-1).firstDay.formatted(.dateTime.month(.wide)), totals: previous,
                                     against: nil, isCurrent: false)
                }

                Picker("Window", selection: $span.animation(GBMotion.pick(GBMotion.move, reduce: reduceMotion))) {
                    ForEach(SummarySpan.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.top, 6)

                SummaryCard(title: "Miles") {
                    MilesChart(buckets: buckets, span: span)
                }

                SummaryCard(title: "Business value") {
                    ValueChart(buckets: buckets, span: span)
                }

                SummaryCard(title: "Business and personal") {
                    KindSplit(bucket: window)
                }

                if !purposes.isEmpty {
                    SummaryCard(title: "Miles by purpose") {
                        PurposeBars(rows: purposes)
                    }
                }
            }
            .padding(.horizontal, GBMetric.gutter)
            .padding(.bottom, 32)
        }
        .asphalt()
        .navigationTitle("Summaries")
        .toolbar {
            Button("Export report", systemImage: "square.and.arrow.up") { showReports = true }
        }
        .sheet(isPresented: $showReports) { NavigationStack { ReportsView() } }
    }
}

/// "2026" over the year's miles, big, with the value logged and drive count.
private struct YearHero: View {
    let year: Int
    let totals: ReportTotals

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(String(year)) so far").gbLabel()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(ReportFormat.miles(tenths: totals.milesTenths))
                    .font(GBType.display(52, .black))
                    .foregroundStyle(GB.paper)
                    .contentTransition(.numericText(value: Double(totals.milesTenths)))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("mi").font(GBType.display(20, .bold)).foregroundStyle(GB.mute)
            }
            HStack(spacing: 8) {
                Text(ReportFormat.money(cents: totals.valueCents))
                    .font(GBType.figure(22))
                    .foregroundStyle(GB.greenInk)
                    .contentTransition(.numericText(value: Double(totals.valueCents)))
                Text("logged · \(totals.drives) drives")
                    .font(GBType.text(.subheadline))
                    .foregroundStyle(GB.mute)
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

/// One month's miles and value, with the change from the month before.
private struct MonthCompareCard: View {
    let title: String
    let totals: ReportTotals
    let against: ReportTotals?
    let isCurrent: Bool

    private var change: Int? {
        // Only when last month had enough driving for a percentage to mean something.
        guard let a = against, a.milesTenths >= 500 else { return nil }
        let c = Int(((Double(totals.milesTenths) - Double(a.milesTenths)) / Double(a.milesTenths) * 100).rounded())
        return abs(c) <= 300 ? c : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).gbLabel(11, color: isCurrent ? GB.fog : GB.mute)
                Spacer(minLength: 4)
                if let c = change {
                    Label("\(abs(c))%", systemImage: c >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(GBType.figure(11))
                        .foregroundStyle(GB.fog)
                        .labelStyle(.titleAndIcon)
                        .accessibilityLabel("\(c >= 0 ? "Up" : "Down") \(abs(c)) percent from last month")
                }
            }
            Text("\(ReportFormat.miles(tenths: totals.milesTenths)) mi")
                .font(GBType.figure(20))
                .foregroundStyle(isCurrent ? GB.paper : GB.fog)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(ReportFormat.money(cents: totals.valueCents))
                .font(GBType.figure(14, bold: false))
                .foregroundStyle(isCurrent ? GB.greenInk : GB.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(GB.card, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

/// A titled card that holds one chart.
struct SummaryCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).gbLabel().accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(GB.card, in: RoundedRectangle(cornerRadius: GBMetric.cardRadius))
    }
}
