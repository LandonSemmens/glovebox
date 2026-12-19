import SwiftUI
import WidgetKit

// MARK: - Month (Home Screen: small, medium, large)

private struct MonthSmall: View {
    let entry: SummaryEntry
    var body: some View {
        let m = entry.snapshot.month(containing: entry.date)
        VStack(alignment: .leading, spacing: 2) {
            WidgetLabel(text: entry.date.monthName)
            MilesFigure(miles: m.miles, size: 34)
            LoggedValue(value: m.value)
            Spacer(minLength: 4)
            ToSortChip(count: entry.snapshot.unsortedCount)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// The comp's medium widget: last drive's map on the left, the month on the right.
private struct MonthMedium: View {
    let entry: SummaryEntry
    var body: some View {
        let m = entry.snapshot.month(containing: entry.date)
        HStack(spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                WidgetRouteMap(snapshot: entry.snapshot)
                if let last = entry.snapshot.lastDrive {
                    Text("Last · \(WidgetText.miles(last.miles)) mi")
                        .font(GBType.figure(10))
                        .foregroundStyle(GB.paper)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(GB.night.opacity(0.85), in: Capsule())
                        .padding(7)
                }
            }
            .frame(width: 128)
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 2) {
                WidgetLabel(text: entry.date.monthName)
                MilesFigure(miles: m.miles, size: 36)
                LoggedValue(value: m.value)
                Spacer(minLength: 4)
                ToSortChip(count: entry.snapshot.unsortedCount)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

private struct MonthLarge: View {
    let entry: SummaryEntry
    var body: some View {
        let s = entry.snapshot
        let m = s.month(containing: entry.date)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    WidgetLabel(text: entry.date.monthName)
                    MilesFigure(miles: m.miles, size: 44)
                    LoggedValue(value: m.value, size: 15)
                }
                Spacer()
                ToSortChip(count: s.unsortedCount)
            }
            BusinessShare(month: m)
            if let days = s.days, !days.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetLabel(text: "Last 7 days")
                    WeekBars(days: days, height: 58)
                }
            }
            Spacer(minLength: 0)
            if let last = s.lastDrive {
                HStack(spacing: 12) {
                    WidgetRouteMap(snapshot: s)
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        WidgetLabel(text: "Last drive")
                        Text(WidgetText.route(start: last.startName, end: last.endName))
                            .font(GBType.text(.subheadline, .semibold))
                            .foregroundStyle(GB.paper)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            Text("\(WidgetText.miles(last.miles)) mi").font(GBType.figure(12)).foregroundStyle(GB.fog)
                            Text(last.startDate, format: .dateTime.weekday(.abbreviated).hour().minute())
                                .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Business share of the month's miles on the lane bar.
private struct BusinessShare: View {
    let month: MonthTotal
    var body: some View {
        let other = max(0, month.miles - month.businessMiles)
        let total = max(month.miles, 0.001)
        GeometryReader { geo in
            HStack(spacing: 2) {
                if month.businessMiles > 0 {
                    Capsule().fill(GB.green).frame(width: geo.size.width * month.businessMiles / total)
                }
                if other > 0 { Capsule().fill(GB.yellow.opacity(0.85)) }
                if month.miles == 0 { Capsule().fill(GB.card) }
            }
        }
        .frame(height: 8)
        .accessibilityLabel("\(Int((month.businessMiles / total * 100).rounded())) percent business")
    }
}

struct MonthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry
    var body: some View {
        Group {
            switch family {
            case .systemLarge: MonthLarge(entry: entry)
            case .systemMedium: MonthMedium(entry: entry)
            default: MonthSmall(entry: entry)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens drives to sort")
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(GB.asphalt, for: .widget)
    }
}

/// Home Screen: miles and value this month, drives waiting, the last drive's map.
/// (The kind string is unchanged so widgets already on the Home Screen keep working.)
struct HomeSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxHomeSummary", provider: SummaryProvider()) { entry in
            MonthWidgetView(entry: entry)
        }
        .configurationDisplayName("This month")
        .description("Miles and business value this month, drives waiting to be sorted and your last drive.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Lock Screen

private struct LockCircular: View {
    let entry: SummaryEntry
    var body: some View {
        let n = entry.snapshot.unsortedCount
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: n == 0 ? "checkmark" : "arrow.left.arrow.right").font(.system(size: 10, weight: .bold))
                Text("\(n)")
                    .font(GBType.display(22, .black))
                    .minimumScaleFactor(0.5)
                Text("to sort").font(.system(size: 8, weight: .semibold))
            }
            .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Glovebox, drives to sort")
        .accessibilityValue("\(n)")
    }
}

/// The comp's Lock Screen widget: "3 drives to sort" over "$214.32 logged · Dec".
private struct LockRectangular: View {
    let entry: SummaryEntry
    var body: some View {
        let n = entry.snapshot.unsortedCount
        let m = entry.snapshot.month(containing: entry.date)
        VStack(alignment: .leading, spacing: 1) {
            Label(n == 0 ? "All sorted" : "\(n) \(n == 1 ? "drive" : "drives") to sort",
                  systemImage: n == 0 ? "checkmark.circle.fill" : "arrow.left.arrow.right")
                .font(GBType.text(.headline, .bold))
                .widgetAccentable()
                .lineLimit(1)
            Text("\(WidgetText.money(m.value)) logged · \(entry.date.shortMonth)")
                .font(GBType.figure(13, bold: false))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("\(WidgetText.miles(m.miles)) mi this month")
                .font(GBType.text(.caption))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct LockInline: View {
    let entry: SummaryEntry
    var body: some View {
        let m = entry.snapshot.month(containing: entry.date)
        Label("\(WidgetText.toSortLabel(entry.snapshot.unsortedCount)) · \(WidgetText.money(m.value))",
              systemImage: "car.fill")
    }
}

struct LockSummaryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry
    var body: some View {
        Group {
            switch family {
            case .accessoryCircular: LockCircular(entry: entry)
            case .accessoryInline: LockInline(entry: entry)
            default: LockRectangular(entry: entry)
            }
        }
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(.clear, for: .widget)
    }
}

/// Lock Screen: drives waiting and this month's value.
struct LockSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxLockSummary", provider: SummaryProvider()) { entry in
            LockSummaryView(entry: entry)
        }
        .configurationDisplayName("To sort")
        .description("Drives waiting to be sorted and what this month is worth. Tap to sort.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
