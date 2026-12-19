import SwiftUI
import SwiftData

/// "Moffett Rd → Airport Blvd" with the full date above it.
struct DetailHeadline: View {
    let drive: Drive

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(drive.startDate.formatted(.dateTime.weekday(.wide).month(.wide).day().year())).gbLabel()
            Text("\(drive.startName.isEmpty ? "Start" : drive.startName) → \(drive.endName.isEmpty ? "End" : drive.endName)")
                .font(GBType.display(26, .extraBold))
                .foregroundStyle(GB.paper)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 4)
    }
}

/// Miles, money and time in three columns.
struct DetailFigures: View {
    let drive: Drive
    let points: [GeoPoint]

    private var duration: TimeInterval { max(0, drive.endDate.timeIntervalSince(drive.startDate)) }
    private var rate: Double { MileageRates.rate(on: drive.startDate) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 0) { columns }
            VStack(alignment: .leading, spacing: 14) { columns }
        }
        .padding(16)
        .background(GB.card, in: RoundedRectangle(cornerRadius: GBMetric.cardRadius))
    }

    @ViewBuilder private var columns: some View {
        Figure(title: "Miles", value: Fmt.miles(drive.miles), unit: "mi", color: GB.paper)
            .frame(maxWidth: .infinity, alignment: .leading)
        Figure(title: drive.classification == .business ? "Value" : "If business",
               value: Fmt.money(drive.miles * rate), unit: nil,
               color: drive.classification == .business ? GB.greenInk : GB.mute)
            .frame(maxWidth: .infinity, alignment: .leading)
        Figure(title: "Time", value: DetailFormat.duration(duration), unit: nil, color: GB.paper)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct Figure: View {
        let title: String
        let value: String
        let unit: String?
        let color: Color
        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).gbLabel(11)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value).font(GBType.figure(24)).foregroundStyle(color)
                        .minimumScaleFactor(0.7).lineLimit(1)
                    if let unit { Text(unit).font(GBType.display(13, .bold)).foregroundStyle(GB.mute) }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Business | Personal, as two big buttons. A highlight slides to the chosen one.
struct KindPicker: View {
    let drive: Drive
    @Environment(\.modelContext) private var ctx
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 6) {
            option(.business)
            option(.personal)
        }
        .padding(5)
        .background(GB.card, in: RoundedRectangle(cornerRadius: 18))
        .sensoryFeedback(.selection, trigger: drive.classificationRaw)
    }

    private func option(_ kind: Classification) -> some View {
        let on = drive.classification == kind
        return Button {
            guard !on else { return }
            withAnimation(GBMotion.pick(GBMotion.move, reduce: reduceMotion)) {
                EditHistory.shared.perform("Sorted as \(kind.label)", [drive]) { Store.sort(drive, as: kind, in: ctx) }
            }
        } label: {
            Label(kind.label, systemImage: kind.symbol)
                .font(GBType.text(.body, .bold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(on ? (kind == .business ? GB.paper : GB.asphalt) : GB.fog)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(kind == .business ? GB.green : GB.yellow)
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Start, each stop along the way, end, with times and how long each stop lasted.
struct DetailTimeline: View {
    let drive: Drive
    let stops: [RouteStop]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Step(mark: .start, title: drive.startName.isEmpty ? "Start" : drive.startName,
                 detail: nil, time: drive.startDate, last: false)
            ForEach(Array(stops.enumerated()), id: \.offset) { i, s in
                Step(mark: .stop(i + 1), title: "Stop \(i + 1)",
                     detail: "Stopped \(DetailFormat.duration(s.duration))", time: s.arrive, last: false)
            }
            Step(mark: .end, title: drive.roundTrip ? RoundTrip.label(drive.endName) : (drive.endName.isEmpty ? "End" : drive.endName),
                 detail: nil, time: drive.endDate, last: true)
        }
        .padding(.vertical, 4)
    }

    enum Mark { case start, stop(Int), end }

    private struct Step: View {
        let mark: Mark
        let title: String
        let detail: String?
        let time: Date
        let last: Bool

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    dot.frame(width: 22, height: 22)
                    if !last {
                        Rectangle().fill(GB.line).frame(width: 2).frame(minHeight: 22)
                    }
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(GBType.text(.body, .medium)).foregroundStyle(GB.paper)
                    if let detail {
                        Text(detail).font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    }
                }
                .padding(.top, 1)
                .padding(.bottom, last ? 0 : 14)
                Spacer(minLength: 8)
                Text(time, format: .dateTime.hour().minute())
                    .font(GBType.figure(14, bold: false))
                    .foregroundStyle(GB.fog)
                    .padding(.top, 2)
            }
            .accessibilityElement(children: .combine)
        }

        @ViewBuilder private var dot: some View {
            switch mark {
            case .start:
                Circle().strokeBorder(GB.greenInk, lineWidth: 3).padding(3)
            case .stop(let n):
                Text("\(n)").font(GBType.figure(11)).foregroundStyle(GB.paper)
                    .frame(width: 22, height: 22).background(GB.raised, in: Circle())
            case .end:
                Circle().fill(GB.yellow).padding(3)
            }
        }
    }
}

/// Expenses on this drive, with a running total. Adding them happens in Edit.
struct DetailExpenses: View {
    let drive: Drive

    var body: some View {
        let items = drive.expenses.sorted { $0.date < $1.date }
        let total = drive.expenseTotals.totalCents
        if !items.isEmpty || total > 0 {
            DetailCard(title: "Expenses") {
                ForEach(items) { e in
                    HStack(spacing: 10) {
                        Image(systemName: e.kind.symbol).foregroundStyle(GB.fog).frame(width: 24)
                        Text(e.note.isEmpty ? e.kind.label : "\(e.kind.label) · \(e.note)")
                            .font(GBType.text(.body)).foregroundStyle(GB.paper).lineLimit(1)
                        Spacer()
                        if !e.receiptFile.isEmpty {
                            Image(systemName: "doc.text.image").foregroundStyle(GB.mute)
                                .accessibilityLabel("Receipt photo")
                        }
                        Text(Fmt.money(e.amount)).font(GBType.figure(15)).foregroundStyle(GB.paper)
                    }
                    .frame(minHeight: 40)
                    FactDivider()
                }
                HStack {
                    Text("Total").font(GBType.text(.body, .semibold)).foregroundStyle(GB.fog)
                    Spacer()
                    Text(ReportFormat.money(cents: total)).font(GBType.figure(17)).foregroundStyle(GB.paper)
                }
                .frame(minHeight: 40)
            }
        }
    }
}

/// Shown instead of a map when a drive has no recorded route.
struct NoRouteCard: View {
    let manual: Bool
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: manual ? "hand.draw" : "map")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(GB.mute)
                .frame(width: 48, height: 48)
                .background(GB.raised, in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text(manual ? "Added by hand" : "No route recorded")
                    .font(GBType.text(.body, .semibold)).foregroundStyle(GB.paper)
                Text("There is no GPS route to show for this drive.")
                    .font(GBType.text(.footnote)).foregroundStyle(GB.mute)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(GB.card, in: RoundedRectangle(cornerRadius: GBMetric.cardRadius))
    }
}

/// A titled group on the detail screen.
struct DetailCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).gbLabel().accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GB.card, in: RoundedRectangle(cornerRadius: GBMetric.cardRadius))
        }
    }
}

struct FactRow: View {
    let title: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(GBType.text(.body)).foregroundStyle(GB.fog)
            Spacer(minLength: 12)
            Text(value).font(GBType.text(.body, .medium)).foregroundStyle(GB.paper)
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// A fact you can change in place from a menu.
struct DetailPickerRow<Items: View>: View {
    let title: String
    let value: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack {
                Text(title).font(GBType.text(.body)).foregroundStyle(GB.fog)
                Spacer(minLength: 12)
                Text(value).font(GBType.text(.body, .medium)).foregroundStyle(GB.paper)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GB.mute)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(title): \(value)")
        .accessibilityHint("Opens a menu to change it")
    }
}

struct ActionRow: View {
    let title: String
    let symbol: String
    var enabled = true
    var tint: Color = GB.paper
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24)
                Text(title).font(GBType.text(.body, .medium))
                Spacer()
            }
            .foregroundStyle(enabled ? tint : GB.dim)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct FactDivider: View {
    var body: some View {
        Rectangle().fill(GB.line).frame(height: 1).accessibilityHidden(true)
    }
}

enum DetailFormat {
    /// "42 min", "1 h 05 min", "45 s".
    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        if s < 60 { return "\(s) s" }
        let m = s / 60
        if m < 60 { return "\(m) min" }
        return String(format: "%d h %02d min", m / 60, m % 60)
    }
}
