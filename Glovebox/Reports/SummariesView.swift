import SwiftUI
import SwiftData
import Charts

private enum Span: String, CaseIterable, Identifiable {
    case weeks = "12 weeks", months = "12 months"
    var id: String { rawValue }
    var granularity: SummaryGranularity { self == .weeks ? .week : .month }
}

private struct MilesPoint: Identifiable {
    let start: Date
    let kind: String
    let miles: Double
    var id: String { "\(start.timeIntervalSince1970)-\(kind)" }
}

private let kindNames = ["Business", "Personal", "Unsorted"]
private let kindColors: [Color] = [.businessBright, .personal, .unsortedGrey]

/// Miles and value by week or month, business versus personal, and where the miles go.
struct SummariesView: View {
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }) private var drives: [Drive]
    @State private var span: Span = .months

    var body: some View {
        let logs = drives.map(\.logDrive)
        let buckets = Summary.buckets(logs, by: span.granularity, count: 12)
        let window = Summary.total(buckets)
        let thisMonth = MileageReport.build(drives: logs, range: .month(MonthKey(containing: .now)), scope: .all)
        let thisYear = MileageReport.build(drives: logs, range: .year(MonthKey(containing: .now).year), scope: .all)
        let points: [MilesPoint] = buckets.flatMap { b in
            [MilesPoint(start: b.start, kind: "Business", miles: b.businessMiles),
             MilesPoint(start: b.start, kind: "Personal", miles: b.personalMiles),
             MilesPoint(start: b.start, kind: "Unsorted", miles: b.unsortedMiles)]
        }
        let slices = points.reduce(into: [String: Double]()) { $0[$1.kind, default: 0] += $1.miles }
        let kindSummary: String = kindNames.map { name -> String in
            let miles: Double = slices[name] ?? 0
            return "\(name) \(Fmt.miles(miles)) miles"
        }.joined(separator: ", ")
        let purposes = Array(Summary.milesByPurpose(logs, in: ReportRange(start: window.start, end: window.end)).prefix(6))

        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    totalCard("This month", thisMonth.totals)
                    totalCard("This year", thisYear.totals)
                }

                Picker("Window", selection: $span) {
                    ForEach(Span.allCases) { s in Text(s.rawValue).tag(s) }
                }
                .pickerStyle(.segmented)

                card("Miles") {
                    Chart(points) { p in
                        BarMark(x: .value("Period", p.start, unit: span.granularity.component),
                                y: .value("Miles", p.miles))
                            .foregroundStyle(by: .value("Type", p.kind))
                    }
                    .chartForegroundStyleScale(domain: kindNames, range: kindColors)
                    .chartXAxis { axisMarks }
                    .frame(height: 200)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Miles per \(span == .weeks ? "week" : "month"), business, personal and unsorted")
                    .accessibilityValue("Last \(span.rawValue): \(kindSummary)")
                }

                card("Business value") {
                    Chart(buckets, id: \.start) { b in
                        BarMark(x: .value("Period", b.start, unit: span.granularity.component),
                                y: .value("Dollars", b.value))
                            .foregroundStyle(Color.businessBright)
                    }
                    .chartXAxis { axisMarks }
                    .frame(height: 160)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Business value per \(span == .weeks ? "week" : "month")")
                    .accessibilityValue("Total \(Fmt.money(window.value)) over the last \(span.rawValue)")
                    Text("Business miles times the IRS rate on each drive's date. Window total \(Fmt.money(window.value)).")
                        .font(.caption).foregroundStyle(.secondary)
                }

                card("Business and personal") {
                    if window.miles == 0 {
                        Text("No drives in this window.").foregroundStyle(.secondary)
                    } else {
                        Chart(kindNames, id: \.self) { k in
                            SectorMark(angle: .value("Miles", slices[k] ?? 0), innerRadius: .ratio(0.6), angularInset: 1.5)
                                .foregroundStyle(by: .value("Type", k))
                        }
                        .chartForegroundStyleScale(domain: kindNames, range: kindColors)
                        .frame(height: 190)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Share of miles")
                        .accessibilityValue(kindSummary)
                        HStack(spacing: 14) {
                            ForEach(Array(kindNames.enumerated()), id: \.offset) { i, k in
                                HStack(spacing: 5) {
                                    Circle().fill(kindColors[i]).frame(width: 8, height: 8).accessibilityHidden(true)
                                    Text("\(k) \(Fmt.miles(slices[k] ?? 0))").font(.caption)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }

                if !purposes.isEmpty {
                    card("Miles by purpose") {
                        ForEach(purposes, id: \.name) { p in
                            HStack {
                                Circle().fill(color(for: p.kind)).frame(width: 8, height: 8)
                                Text(p.name)
                                Spacer()
                                Text("\(Fmt.miles(p.miles)) mi").font(.subheadline.monospacedDigit())
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color.asphalt)
        .navigationTitle("Summaries")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { ReportsView() } label: { Label("Reports", systemImage: "doc.text") }
            }
        }
    }

    private var axisFormat: Date.FormatStyle {
        span == .weeks ? Date.FormatStyle().month(.defaultDigits).day() : Date.FormatStyle().month(.narrow)
    }

    private var axisMarks: some AxisContent {
        AxisMarks(values: .stride(by: span.granularity.component, count: span == .weeks ? 2 : 1)) { _ in
            AxisGridLine()
            AxisValueLabel(format: axisFormat)
        }
    }

    private func color(for kind: LogKind) -> Color {
        switch kind {
        case .business: return .businessBright
        case .personal: return .personal
        case .unsorted: return .unsortedGrey
        }
    }

    private func totalCard(_ title: String, _ t: ReportTotals) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text("\(ReportFormat.miles(tenths: t.milesTenths)) mi").font(.display(22))
            Text(ReportFormat.money(cents: t.valueCents)).font(.subheadline).foregroundStyle(Color.businessBright)
            Text("\(ReportFormat.miles(tenths: t.businessMilesTenths)) business").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.display(16))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
    }
}
