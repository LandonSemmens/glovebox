import SwiftUI
import SwiftData

/// What each purpose's drives are worth at the IRS mileage rates: the year so far, with this
/// month alongside. Business purposes earn the business rate; Medical, Moving and Charity
/// earn their own; commuting and other personal driving earn nothing.
struct PurposeWorthSection: View {
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }) private var drives: [Drive]
    @Query(sort: \Purpose.sortOrder) private var purposes: [Purpose]
    @State private var showAll = false

    private var rows: [PurposeValue] {
        let inputs = drives.compactMap { d -> PurposeValue.Input? in
            guard d.classification != .unsorted else { return nil }
            return PurposeValue.Input(purpose: d.purpose?.name ?? "", isBusiness: d.classification == .business,
                                      date: d.startDate, miles: d.miles)
        }
        return PurposeValue.build(inputs, known: purposes.map { ($0.name, $0.classification == .business) })
    }

    var body: some View {
        let all = rows
        let used = all.filter { $0.drives > 0 }
        let unused = all.filter { $0.drives == 0 }
        let yearCents = all.map(\.yearCents).reduce(0, +)
        let monthCents = all.map(\.monthCents).reduce(0, +)

        Section {
            WorthTotalRow(yearCents: yearCents, monthCents: monthCents)
            if used.isEmpty {
                Text("Sort a few drives and each purpose's value shows up here.")
                    .font(GBType.text(.subheadline))
                    .foregroundStyle(GB.mute)
                    .padding(.vertical, 4)
            }
            ForEach(used) { PurposeWorthRow(row: $0) }
            if !unused.isEmpty {
                DisclosureGroup(isExpanded: $showAll) {
                    ForEach(unused) { PurposeWorthRow(row: $0) }
                } label: {
                    Text("\(unused.count) purposes with no drives this year")
                        .font(GBType.text(.subheadline))
                        .foregroundStyle(GB.mute)
                }
                .tint(GB.mute)
            }
        } header: {
            SettingsHeader("What your drives are worth")
        } footer: {
            SettingsFooter(footer)
        }
        .listRowBackground(GB.card)
    }

    private var footer: String {
        let now = Date.now
        func cents(_ u: DeductibleUse) -> String {
            let m = u.rateMilli(on: now)
            return m % 10 == 0 ? "\(m / 10)¢" : "\(m / 10).\(m % 10)¢"
        }
        return "At today's IRS rates: business \(cents(.business)) a mile, medical and military moving \(cents(.medical)), charity \(cents(.charity)). Commuting and other personal driving aren't deductible. These are deduction amounts; what you save in tax depends on your tax bracket."
    }
}

/// The year's total, big, with this month under it.
private struct WorthTotalRow: View {
    let yearCents: Int
    let monthCents: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(String(Calendar.current.component(.year, from: .now))) so far").gbLabel(11)
            Text(ReportFormat.money(cents: yearCents))
                .font(GBType.figure(34))
                .foregroundStyle(GB.greenInk)
                .contentTransition(.numericText(value: Double(yearCents)))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text("\(ReportFormat.money(cents: monthCents)) this month")
                .font(GBType.figure(14, bold: false))
                .foregroundStyle(GB.fog)
                .contentTransition(.numericText(value: Double(monthCents)))
        }
        .padding(.vertical, 8)
        .animation(GBMotion.move, value: yearCents)
        .accessibilityElement(children: .combine)
    }
}

/// One purpose: name and kind, miles and drives, the year's value and this month's.
private struct PurposeWorthRow: View {
    let row: PurposeValue

    private var deductible: Bool { row.use != nil }
    private var miles: String { Fmt.miles(Double(row.yearMilesTenths) / 10) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Circle()
                .fill(row.isBusiness ? GB.greenInk : GB.yellow)
                .frame(width: 8, height: 8)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.name)
                    .font(GBType.text(.body, .medium))
                    .foregroundStyle(GB.paper)
                Text(row.drives == 0 ? "No drives yet" : "\(miles) mi · \(row.drives) \(row.drives == 1 ? "drive" : "drives")")
                    .font(GBType.text(.caption))
                    .foregroundStyle(GB.mute)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if deductible {
                    Text(ReportFormat.money(cents: row.yearCents))
                        .font(GBType.figure(16))
                        .foregroundStyle(row.yearCents > 0 ? GB.greenInk : GB.dim)
                    Text("\(ReportFormat.money(cents: row.monthCents)) this mo.")
                        .font(GBType.figure(11, bold: false))
                        .foregroundStyle(GB.mute)
                } else {
                    Text("Not deductible")
                        .font(GBType.text(.caption, .medium))
                        .foregroundStyle(GB.dim)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let base = "\(row.name), \(row.isBusiness ? "business" : "personal"), \(miles) miles in \(row.drives) drives this year"
        guard deductible else { return base + ", not deductible" }
        return base + ", worth \(ReportFormat.money(cents: row.yearCents)), \(ReportFormat.money(cents: row.monthCents)) this month"
    }
}
