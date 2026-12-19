import SwiftUI
import Charts

private let kindNames = ["Business", "Personal", "To sort"]
private let kindColors: [Color] = [GB.green, GB.yellow, GB.mute.opacity(0.55)]

private struct MilesPoint: Identifiable {
    let start: Date
    let kind: String
    let miles: Double
    var id: String { "\(start.timeIntervalSince1970)-\(kind)" }
}

/// Which bucket a chart selection falls in.
private func bucket(at date: Date?, in buckets: [SummaryBucket]) -> SummaryBucket? {
    guard let date else { return nil }
    return buckets.first { date >= $0.start && date < $0.end }
}

private func periodName(_ b: SummaryBucket, _ span: SummarySpan) -> String {
    span == .weeks ? "Week of \(b.start.formatted(.dateTime.month(.abbreviated).day()))"
                   : b.start.formatted(.dateTime.month(.wide).year())
}

/// Stacked miles per week or month. Bars grow in once; touch and drag to read any bar.
struct MilesChart: View {
    let buckets: [SummaryBucket]
    let span: SummarySpan
    @State private var picked: Date?
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var points: [MilesPoint] {
        buckets.flatMap { b in
            [MilesPoint(start: b.start, kind: kindNames[0], miles: b.businessMiles),
             MilesPoint(start: b.start, kind: kindNames[1], miles: b.personalMiles),
             MilesPoint(start: b.start, kind: kindNames[2], miles: b.unsortedMiles)]
        }
    }

    var body: some View {
        let total = Summary.total(buckets)
        let sel = bucket(at: picked, in: buckets)
        VStack(alignment: .leading, spacing: 10) {
            ChartReadout(title: sel.map { periodName($0, span) } ?? "Last \(span.rawValue)",
                         value: "\(Fmt.miles(sel?.miles ?? total.miles)) mi",
                         detail: "\(Fmt.miles(sel?.businessMiles ?? total.businessMiles)) business")
            Chart(points) { p in
                BarMark(x: .value("Period", p.start, unit: span.granularity.component),
                        y: .value("Miles", grown ? p.miles : 0))
                    .foregroundStyle(by: .value("Kind", p.kind))
                    .cornerRadius(3)
                    .opacity(sel == nil || sel?.start == p.start ? 1 : 0.35)
            }
            .chartForegroundStyleScale(domain: kindNames, range: kindColors)
            .chartLegend(.hidden)
            .chartXSelection(value: $picked)
            .chartXAxis { xAxis(span) }
            .chartYAxis { yAxis }
            .frame(height: 190)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Miles per \(span.unitName)")
            .accessibilityValue("Last \(span.rawValue): \(Fmt.miles(total.miles)) miles, \(Fmt.miles(total.businessMiles)) business")
            ChartLegend()
        }
        .onAppear { grow() }
        .sensoryFeedback(.selection, trigger: sel?.start)
    }

    private func grow() {
        guard !grown else { return }
        if reduceMotion { grown = true } else { withAnimation(GBMotion.arrive.delay(0.1)) { grown = true } }
    }
}

/// Business value per week or month as a line with a soft fill.
struct ValueChart: View {
    let buckets: [SummaryBucket]
    let span: SummarySpan
    @State private var picked: Date?
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let total = Summary.total(buckets)
        let sel = bucket(at: picked, in: buckets)
        VStack(alignment: .leading, spacing: 10) {
            ChartReadout(title: sel.map { periodName($0, span) } ?? "Last \(span.rawValue)",
                         value: Fmt.money(sel?.value ?? total.value),
                         detail: "at the IRS rate", valueColor: GB.greenInk)
            Chart(buckets, id: \.start) { b in
                AreaMark(x: .value("Period", b.start, unit: span.granularity.component),
                         y: .value("Dollars", grown ? b.value : 0))
                    .foregroundStyle(GB.greenInk.opacity(0.14))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Period", b.start, unit: span.granularity.component),
                         y: .value("Dollars", grown ? b.value : 0))
                    .foregroundStyle(GB.greenInk)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                if let sel, sel.start == b.start {
                    PointMark(x: .value("Period", b.start, unit: span.granularity.component),
                              y: .value("Dollars", b.value))
                        .foregroundStyle(GB.paper)
                        .symbolSize(60)
                }
            }
            .chartXSelection(value: $picked)
            .chartXAxis { xAxis(span) }
            .chartYAxis { yAxis }
            .frame(height: 150)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Business value per \(span.unitName)")
            .accessibilityValue("Total \(Fmt.money(total.value)) over the last \(span.rawValue)")
        }
        .onAppear {
            guard !grown else { return }
            if reduceMotion { grown = true } else { withAnimation(GBMotion.arrive.delay(0.15)) { grown = true } }
        }
        .sensoryFeedback(.selection, trigger: sel?.start)
    }
}

/// The window's miles laid out on the lane bar, with each kind's share.
struct KindSplit: View {
    let bucket: SummaryBucket

    var body: some View {
        if bucket.miles == 0 {
            Text("No drives in this window yet.")
                .font(GBType.text(.subheadline))
                .foregroundStyle(GB.mute)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                SplitBar(business: bucket.businessMiles, personal: bucket.personalMiles,
                         unsorted: bucket.unsortedMiles, showsScale: false, height: 12)
                HStack(alignment: .top, spacing: 0) {
                    share(kindNames[0], kindColors[0], bucket.businessMiles)
                    share(kindNames[1], kindColors[1], bucket.personalMiles)
                    share(kindNames[2], kindColors[2], bucket.unsortedMiles)
                }
            }
        }
    }

    private func share(_ name: String, _ color: Color, _ miles: Double) -> some View {
        let pct = bucket.miles > 0 ? Int((miles / bucket.miles * 100).rounded()) : 0
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
                Text(name).font(GBType.text(.caption, .medium)).foregroundStyle(GB.fog)
            }
            Text("\(pct)%").font(GBType.figure(18)).foregroundStyle(GB.paper)
            Text("\(Fmt.miles(miles)) mi").font(GBType.figure(12, bold: false)).foregroundStyle(GB.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Top purposes by miles as horizontal bars that slide out once.
struct PurposeBars: View {
    let rows: [PurposeMiles]
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let top = max(rows.map(\.miles).max() ?? 1, 0.1)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, p in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(p.name).font(GBType.text(.subheadline, .medium)).foregroundStyle(GB.paper)
                        Spacer()
                        Text("\(Fmt.miles(p.miles)) mi").font(GBType.figure(13)).foregroundStyle(GB.fog)
                    }
                    GeometryReader { geo in
                        Capsule().fill(GB.raised)
                            .overlay(alignment: .leading) {
                                Capsule().fill(color(p.kind))
                                    .frame(width: grown ? max(6, geo.size.width * p.miles / top) : 6)
                            }
                    }
                    .frame(height: 6)
                }
                .accessibilityElement(children: .combine)
                .animation(reduceMotion ? nil : GBMotion.arrive.delay(Double(i) * 0.05), value: grown)
            }
        }
        .onAppear { grown = true }
    }

    private func color(_ kind: LogKind) -> Color {
        switch kind {
        case .business: return GB.green
        case .personal: return GB.yellow
        case .unsorted: return GB.mute
        }
    }
}

/// The figure above a chart: the selected bar's numbers, or the whole window's.
private struct ChartReadout: View {
    let title: String
    let value: String
    let detail: String
    var valueColor: Color = GB.paper

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(GBType.text(.caption, .medium)).foregroundStyle(GB.mute)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value).font(GBType.figure(24)).foregroundStyle(valueColor)
                    .contentTransition(.numericText())
                Text(detail).font(GBType.text(.caption)).foregroundStyle(GB.mute)
            }
        }
        .animation(GBMotion.tap, value: value)
    }
}

private struct ChartLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach(Array(kindNames.enumerated()), id: \.offset) { i, k in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(kindColors[i]).frame(width: 10, height: 10)
                    Text(k).font(GBType.text(.caption)).foregroundStyle(GB.mute)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private func xAxis(_ span: SummarySpan) -> some AxisContent {
    AxisMarks(values: .stride(by: span.granularity.component, count: span == .weeks ? 3 : 2)) { _ in
        AxisValueLabel(format: span == .weeks ? Date.FormatStyle().month(.defaultDigits).day()
                                              : Date.FormatStyle().month(.abbreviated))
            .font(GBType.figure(10, bold: false))
            .foregroundStyle(GB.dim)
    }
}

private var yAxis: some AxisContent {
    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            .foregroundStyle(GB.line)
        AxisValueLabel()
            .font(GBType.figure(10, bold: false))
            .foregroundStyle(GB.dim)
    }
}
