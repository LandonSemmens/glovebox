import SwiftUI

/// The month at a glance: miles (large), business dollars logged, drive count, and the lane bar.
/// Numbers roll when they change, e.g. right after a swipe adds a business drive.
struct MonthHero: View {
    let totals: ReportTotals
    let isCurrentMonth: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    private var miles: Double { Double(totals.milesTenths) / 10 }
    private var dollars: Double { Double(totals.valueCents) / 100 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 12))
            layout {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(miles, format: .number.precision(.fractionLength(miles < 100 ? 1 : 0)))
                        .font(GBType.display(56))
                        .foregroundStyle(GB.paper)
                        .contentTransition(.numericText(value: miles))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("mi")
                        .font(GBType.display(18, .bold))
                        .foregroundStyle(GB.mute)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                    Text(dollars, format: .currency(code: "USD"))
                        .font(GBType.figure(24))
                        .foregroundStyle(GB.greenInk)
                        .contentTransition(.numericText(value: dollars))
                    Text("logged · \(totals.drives) \(totals.drives == 1 ? "drive" : "drives")")
                        .font(GBType.text(.caption))
                        .foregroundStyle(GB.mute)
                }
                .padding(.bottom, 6)
            }
            SplitBar(business: Double(totals.businessMilesTenths) / 10,
                     personal: Double(totals.personalMilesTenths) / 10,
                     unsorted: Double(totals.unsortedMilesTenths) / 10)
        }
        .animation(GBMotion.move, value: totals.milesTenths)
        .animation(GBMotion.move, value: totals.valueCents)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(isCurrentMonth ? "This month so far" : "Month total"): \(Fmt.miles(miles)) miles, \(Fmt.money(dollars)) business value, \(totals.drives) drives")
    }
}
