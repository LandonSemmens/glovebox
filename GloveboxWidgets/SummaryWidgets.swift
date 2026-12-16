import SwiftUI
import WidgetKit

/// Mile Marker palette (same values as the app's Theme.swift, which the extension can't see).
enum WG {
    static let asphalt = Color(red: 0x17 / 255, green: 0x19 / 255, blue: 0x1C / 255)
    static let card = Color(red: 0x24 / 255, green: 0x28 / 255, blue: 0x2D / 255)
    static let green = Color(red: 0x2F / 255, green: 0xAE / 255, blue: 0x7C / 255)
    static let yellow = Color(red: 0xF2 / 255, green: 0xC2 / 255, blue: 0x30 / 255)
    static let paper = Color(red: 0xF3 / 255, green: 0xF5 / 255, blue: 0xF1 / 255)
    static let grey = Color(red: 0x8A / 255, green: 0x90 / 255, blue: 0x99 / 255)
}

struct SummaryEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

extension WidgetSnapshot {
    /// Shown in the widget gallery and as the placeholder.
    static var sample: WidgetSnapshot {
        let now = Date.now
        let day: TimeInterval = 86_400
        return WidgetSnapshot.build(from: [
            SnapshotDrive(startDate: now.addingTimeInterval(-3 * day), endDate: now.addingTimeInterval(-3 * day + 1500),
                          startName: "Home", endName: "Smith & Co", miles: 18.4, classification: "business", value: 13.98),
            SnapshotDrive(startDate: now.addingTimeInterval(-2 * day), endDate: now.addingTimeInterval(-2 * day + 900),
                          startName: "Smith & Co", endName: "Office", miles: 9.2, classification: "business", value: 6.99),
            SnapshotDrive(startDate: now.addingTimeInterval(-3600), endDate: now.addingTimeInterval(-2400),
                          startName: "Office", endName: "Home", miles: 12.6, classification: "unsorted", value: 0),
        ], now: now)
    }
}

struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        completion(SummaryEntry(date: .now, snapshot: context.isPreview ? .sample : WidgetSnapshotStore.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let snap = WidgetSnapshotStore.read()
        let now = Date.now
        var entries = [SummaryEntry(date: now, snapshot: snap)]
        // A second entry at the start of next month, so "this month" resets by itself.
        if let next = WidgetSnapshot.startOfNextMonth(after: now) {
            entries.append(SummaryEntry(date: next, snapshot: snap))
        }
        // The app reloads the timeline after every drive change; this is the safety net.
        let refresh = Calendar.current.date(byAdding: .hour, value: 6, to: now) ?? now.addingTimeInterval(21_600)
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}

// MARK: - Pieces

private struct MonthLabel: View {
    let date: Date
    var body: some View {
        Text(date, format: .dateTime.month(.wide))
            .textCase(.uppercase)
            .font(.caption2.weight(.bold))
            .tracking(0.6)
            .foregroundStyle(WG.grey)
    }
}

private struct MilesBlock: View {
    let entry: SummaryEntry
    var big: CGFloat = 34
    var body: some View {
        let m = entry.snapshot.month(containing: entry.date)
        VStack(alignment: .leading, spacing: 2) {
            MonthLabel(date: entry.date)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(WidgetText.miles(m.miles))
                    .font(.system(size: big, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(WG.paper)
                Text("mi").font(.subheadline.weight(.semibold)).foregroundStyle(WG.grey)
            }
            Text(WidgetText.money(m.value))
                .font(.system(.headline, design: .rounded).weight(.bold))
                .foregroundStyle(WG.green)
            Text("business value")
                .font(.caption2)
                .foregroundStyle(WG.grey)
        }
    }
}

private struct ToSortPill: View {
    let count: Int
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: count == 0 ? "checkmark.circle.fill" : "arrow.left.arrow.right")
            Text(WidgetText.toSortLabel(count))
        }
        .font(.caption.weight(.bold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .foregroundStyle(count == 0 ? WG.green : WG.asphalt)
        .background(count == 0 ? WG.green.opacity(0.18) : WG.yellow, in: Capsule())
    }
}

private struct LastDriveBlock: View {
    let drive: LastDrive?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("LAST DRIVE")
                .font(.caption2.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(WG.grey)
            if let d = drive {
                Text(WidgetText.route(start: d.startName, end: d.endName))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WG.paper)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text("\(WidgetText.miles(d.miles)) mi")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(WG.paper)
                    Text(d.startDate, format: .dateTime.month(.abbreviated).day())
                        .font(.caption)
                        .foregroundStyle(WG.grey)
                    Circle().fill(color(d.classification)).frame(width: 7, height: 7)
                }
            } else {
                Text("No drives yet").font(.subheadline).foregroundStyle(WG.grey)
            }
        }
    }

    private func color(_ c: String) -> Color {
        switch c {
        case "business": return WG.green
        case "personal": return WG.yellow
        default: return WG.grey
        }
    }
}

// MARK: - Home Screen

private struct HomeSmallView: View {
    let entry: SummaryEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MilesBlock(entry: entry)
            Spacer(minLength: 4)
            ToSortPill(count: entry.snapshot.unsortedCount)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct HomeMediumView: View {
    let entry: SummaryEntry
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            MilesBlock(entry: entry, big: 38)
                .frame(maxWidth: .infinity, alignment: .leading)
            RoundedRectangle(cornerRadius: 1).fill(WG.card).frame(width: 2)
            VStack(alignment: .leading, spacing: 10) {
                ToSortPill(count: entry.snapshot.unsortedCount)
                LastDriveBlock(drive: entry.snapshot.lastDrive)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Lock Screen

private struct LockCircularView: View {
    let entry: SummaryEntry
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 10, weight: .bold))
                Text("\(entry.snapshot.unsortedCount)")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                Text("to sort").font(.system(size: 8, weight: .semibold))
            }
            .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Glovebox, drives to sort")
        .accessibilityValue("\(entry.snapshot.unsortedCount)")
    }
}

private struct LockRectangularView: View {
    let entry: SummaryEntry
    var body: some View {
        let m = entry.snapshot.month(containing: entry.date)
        VStack(alignment: .leading, spacing: 1) {
            Label("Glovebox", systemImage: "car.fill")
                .font(.caption2.weight(.bold))
                .widgetAccentable()
            Text("\(WidgetText.miles(m.miles)) mi  \(WidgetText.money(m.value))")
                .font(.headline.monospacedDigit())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text("\(WidgetText.toSortLabel(entry.snapshot.unsortedCount)) · this month")
                .font(.caption2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct LockInlineView: View {
    let entry: SummaryEntry
    var body: some View {
        let m = entry.snapshot.month(containing: entry.date)
        Label("\(WidgetText.toSortLabel(entry.snapshot.unsortedCount)) · \(WidgetText.miles(m.miles)) mi",
              systemImage: "car.fill")
    }
}

// MARK: - Widgets

struct HomeSummaryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry
    var body: some View {
        Group {
            if family == .systemMedium {
                HomeMediumView(entry: entry)
            } else {
                HomeSmallView(entry: entry)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens drives to sort")
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(WG.asphalt, for: .widget)
    }
}

struct LockSummaryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry
    var body: some View {
        Group {
            switch family {
            case .accessoryCircular: LockCircularView(entry: entry)
            case .accessoryInline: LockInlineView(entry: entry)
            default: LockRectangularView(entry: entry)
            }
        }
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(.clear, for: .widget)
    }
}

/// Home Screen: miles and value this month, drives waiting, last drive.
struct HomeSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxHomeSummary", provider: SummaryProvider()) { entry in
            HomeSummaryView(entry: entry)
        }
        .configurationDisplayName("Glovebox")
        .description("Miles and business value this month, and how many drives are waiting to be sorted. Tap to sort.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Lock Screen: drives waiting and this month's miles.
struct LockSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxLockSummary", provider: SummaryProvider()) { entry in
            LockSummaryView(entry: entry)
        }
        .configurationDisplayName("Glovebox")
        .description("Drives waiting to be sorted and miles this month. Tap to sort.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
