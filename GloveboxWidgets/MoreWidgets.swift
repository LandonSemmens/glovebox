import SwiftUI
import WidgetKit

// MARK: - To sort (small): how many drives wait, and what they'd be worth

private struct ToSortView: View {
    let entry: SummaryEntry
    var body: some View {
        let s = entry.snapshot
        VStack(alignment: .leading, spacing: 2) {
            WidgetLabel(text: "To sort", color: s.unsortedCount == 0 ? GB.mute : GB.yellow)
            Text("\(s.unsortedCount)")
                .font(GBType.display(52, .black))
                .foregroundStyle(s.unsortedCount == 0 ? GB.greenInk : GB.paper)
                .widgetAccentable()
            Spacer(minLength: 0)
            if s.unsortedCount == 0 {
                Text("All sorted").font(GBType.text(.subheadline, .semibold)).foregroundStyle(GB.fog)
            } else {
                Text("\(WidgetText.miles(s.unsortedMiles)) mi waiting")
                    .font(GBType.figure(12, bold: false)).foregroundStyle(GB.fog)
                LoggedValue(value: s.unsortedValue ?? 0, size: 12, suffix: "if business")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(GB.asphalt, for: .widget)
    }
}

struct ToSortWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxToSort", provider: SummaryProvider()) { entry in
            ToSortView(entry: entry)
        }
        .configurationDisplayName("To sort")
        .description("Drives waiting for Business or Personal, and what they'd be worth as business.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Week (medium): miles per day for the last 7 days

private struct WeekView: View {
    let entry: SummaryEntry
    var body: some View {
        let days = entry.snapshot.days ?? []
        let miles = days.map(\.miles).reduce(0, +)
        let value = days.map(\.value).reduce(0, +)
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                WidgetLabel(text: "Last 7 days")
                MilesFigure(miles: miles, size: 30)
                LoggedValue(value: value, size: 12)
                Spacer(minLength: 0)
                if let today = days.last {
                    Text("Today \(WidgetText.miles(today.miles)) mi")
                        .font(GBType.figure(11, bold: false))
                        .foregroundStyle(GB.mute)
                }
            }
            .frame(width: 118, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            if days.isEmpty {
                Text("Open Glovebox once to fill this in.")
                    .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WeekBars(days: days, height: 96)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last 7 days: \(WidgetText.miles(miles)) miles, \(WidgetText.money(value)) business value")
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(GB.asphalt, for: .widget)
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxWeek", provider: SummaryProvider()) { entry in
            WeekView(entry: entry)
        }
        .configurationDisplayName("This week")
        .description("Miles for each of the last 7 days, business and personal.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Year to date (small, medium): the deduction so far

private struct YearView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry
    var body: some View {
        let y = entry.snapshot.year(containing: entry.date)
        let yearText = String(Calendar.current.component(.year, from: entry.date))
        Group {
            if family == .systemMedium {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        WidgetLabel(text: "\(yearText) so far")
                        Text(WidgetText.money(y.value))
                            .font(GBType.figure(30))
                            .foregroundStyle(GB.greenInk)
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                            .widgetAccentable()
                        Text("\(WidgetText.miles(y.businessMiles)) business mi")
                            .font(GBType.figure(11, bold: false)).foregroundStyle(GB.fog)
                        Spacer(minLength: 0)
                        Text("Deduction at the IRS rate").font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    }
                    .frame(width: 130, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    YearBars(snapshot: entry.snapshot, date: entry.date, height: 92)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    WidgetLabel(text: "\(yearText) so far")
                    Text(WidgetText.money(y.value))
                        .font(GBType.figure(24))
                        .foregroundStyle(GB.greenInk)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .widgetAccentable()
                    Text("\(WidgetText.miles(y.businessMiles)) business mi")
                        .font(GBType.figure(10, bold: false)).foregroundStyle(GB.fog)
                    Spacer(minLength: 6)
                    YearBars(snapshot: entry.snapshot, date: entry.date, height: 34)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(yearText) so far: \(WidgetText.money(y.value)) business value, \(WidgetText.miles(y.businessMiles)) business miles")
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(GB.asphalt, for: .widget)
    }
}

struct YearWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxYear", provider: SummaryProvider()) { entry in
            YearView(entry: entry)
        }
        .configurationDisplayName("Year so far")
        .description("Your business mileage deduction for the year, month by month.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Last drive (small, medium): the route on a map

private struct LastDriveView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry

    var body: some View {
        let s = entry.snapshot
        Group {
            if let last = s.lastDrive {
                if family == .systemMedium {
                    HStack(spacing: 14) {
                        WidgetRouteMap(snapshot: s)
                            .frame(width: 128)
                            .frame(maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        details(last, big: true)
                    }
                } else {
                    // The map is the whole background; the miles sit in a chip on top.
                    HStack(spacing: 6) {
                        Text("\(WidgetText.miles(last.miles)) mi").font(GBType.figure(13)).foregroundStyle(GB.paper)
                        kindDot(last.classification)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(GB.night.opacity(0.85), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetLabel(text: "Last drive")
                    Spacer(minLength: 0)
                    Text("No drives yet").font(GBType.text(.subheadline, .semibold)).foregroundStyle(GB.fog)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(for: .widget) {
            if family == .systemSmall && s.lastDrive != nil {
                WidgetRouteMap(snapshot: s)
            } else {
                GB.asphalt
            }
        }
    }

    private func details(_ d: LastDrive, big: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            WidgetLabel(text: "Last drive")
            Text(WidgetText.route(start: d.startName, end: d.endName))
                .font(GBType.text(.subheadline, .semibold))
                .foregroundStyle(GB.paper)
                .lineLimit(2)
            MilesFigure(miles: d.miles, size: 26)
            HStack(spacing: 6) {
                kindDot(d.classification)
                if d.classification == "business" {
                    Text(WidgetText.money(d.value)).font(GBType.figure(12)).foregroundStyle(GB.greenInk)
                } else {
                    Text(d.classification == "personal" ? "Personal" : "To sort")
                        .font(GBType.text(.caption, .semibold)).foregroundStyle(GB.fog)
                }
            }
            Spacer(minLength: 0)
            Text(d.startDate, format: .dateTime.weekday(.abbreviated).hour().minute())
                .font(GBType.text(.caption)).foregroundStyle(GB.mute)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func kindDot(_ kind: String) -> some View {
        Circle()
            .fill(kind == "business" ? GB.greenInk : (kind == "personal" ? GB.yellow : GB.mute))
            .frame(width: 8, height: 8)
    }

    private var label: String {
        guard let d = entry.snapshot.lastDrive else { return "No drives yet" }
        return "Last drive, \(WidgetText.route(start: d.startName, end: d.endName)), \(WidgetText.miles(d.miles)) miles"
    }
}

struct LastDriveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxLastDrive", provider: SummaryProvider()) { entry in
            LastDriveView(entry: entry)
        }
        .configurationDisplayName("Last drive")
        .description("Your most recent drive on a map, with its miles and value.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Lock Screen: year so far

private struct LockYearView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SummaryEntry
    var body: some View {
        let y = entry.snapshot.year(containing: entry.date)
        let m = entry.snapshot.month(containing: entry.date)
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text("$").font(.system(size: 10, weight: .bold))
                        Text(short(y.value))
                            .font(GBType.figure(15))
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                        Text("this yr").font(.system(size: 8, weight: .semibold))
                    }
                    .padding(.horizontal, 4)
                    .widgetAccentable()
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Label("\(String(Calendar.current.component(.year, from: entry.date))) so far", systemImage: "briefcase.fill")
                        .font(GBType.text(.caption, .bold))
                        .widgetAccentable()
                    Text(WidgetText.money(y.value))
                        .font(GBType.figure(20))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("\(WidgetText.money(m.value)) in \(entry.date.shortMonth)")
                        .font(GBType.text(.caption))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Business value this year, \(WidgetText.money(y.value))")
        .widgetURL(WidgetSnapshotStore.toSortURL)
        .containerBackground(.clear, for: .widget)
    }

    /// "214", "1.2k", "12k".
    private func short(_ v: Double) -> String {
        if v >= 10_000 { return "\(Int((v / 1000).rounded()))k" }
        if v >= 1000 { return String(format: "%.1fk", v / 1000) }
        return "\(Int(v.rounded()))"
    }
}

struct LockYearWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GloveboxLockYear", provider: SummaryProvider()) { entry in
            LockYearView(entry: entry)
        }
        .configurationDisplayName("Year so far")
        .description("Your business mileage value for the year.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}
