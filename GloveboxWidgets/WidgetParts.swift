import SwiftUI
import WidgetKit

// Shared pieces for the Home and Lock Screen widgets, in the app's Mile Marker look.

struct SummaryEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

extension WidgetSnapshot {
    /// Shown in the widget gallery and as the placeholder.
    static var sample: WidgetSnapshot {
        let now = Date.now
        let day: TimeInterval = 86_400
        var drives: [SnapshotDrive] = []
        let kinds = ["business", "business", "personal", "business", "unsorted", "business", "personal"]
        for i in 0..<14 {
            let start = now.addingTimeInterval(-Double(i) * day * 0.9 - 3600)
            let miles = [18.4, 9.2, 12.6, 22.1, 6.3, 14.6, 31.0][i % 7]
            let kind = kinds[i % 7]
            drives.append(SnapshotDrive(startDate: start, endDate: start.addingTimeInterval(1500),
                                        startName: "Home", endName: "Harbor Supply Co", miles: miles,
                                        classification: kind, value: kind == "business" ? miles * 0.76 : 0))
        }
        return WidgetSnapshot.build(from: drives, now: now)
    }
}

struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        let real = WidgetSnapshotStore.read()
        let useSample = context.isPreview && real.generatedAt == .distantPast
        completion(SummaryEntry(date: .now, snapshot: useSample ? .sample : real))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let snap = WidgetSnapshotStore.read()
        let now = Date.now
        var entries = [SummaryEntry(date: now, snapshot: snap)]
        // Entries at midnight and at the start of next month, so "today" and "this month" roll over.
        let cal = Calendar.current
        if let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) {
            entries.append(SummaryEntry(date: midnight, snapshot: snap))
        }
        if let next = WidgetSnapshot.startOfNextMonth(after: now), next > (entries.last?.date ?? now) {
            entries.append(SummaryEntry(date: next, snapshot: snap))
        }
        // The app reloads the timeline after every drive change; this is the safety net.
        let refresh = cal.date(byAdding: .hour, value: 6, to: now) ?? now.addingTimeInterval(21_600)
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}

/// "DECEMBER" in tracked caps.
struct WidgetLabel: View {
    let text: String
    var color: Color = GB.mute
    var body: some View {
        Text(text).gbLabel(10, color: color)
    }
}

/// Big miles figure with a small "mi".
struct MilesFigure: View {
    let miles: Double
    var size: CGFloat = 36
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(WidgetText.miles(miles))
                .font(GBType.display(size, .black))
                .foregroundStyle(GB.paper)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .widgetAccentable()
            Text("mi").font(GBType.display(size * 0.36, .bold)).foregroundStyle(GB.mute)
        }
    }
}

/// "$214.32 logged" in green mono.
struct LoggedValue: View {
    let value: Double
    var size: CGFloat = 13
    var suffix = "logged"
    var body: some View {
        HStack(spacing: 4) {
            Text(WidgetText.money(value)).font(GBType.figure(size)).foregroundStyle(GB.greenInk)
            if !suffix.isEmpty {
                Text(suffix).font(GBType.text(.caption)).foregroundStyle(GB.mute)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// Yellow "3 to sort" chip, or a quiet green "All sorted".
struct ToSortChip: View {
    let count: Int
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: count == 0 ? "checkmark" : "arrow.left.arrow.right")
                .font(.system(size: 10, weight: .bold))
            Text(WidgetText.toSortLabel(count)).font(GBType.text(.caption, .bold))
        }
        .padding(.horizontal, 9)
        .frame(height: 24)
        .foregroundStyle(count == 0 ? GB.greenInk : GB.asphalt)
        .background(count == 0 ? GB.green.opacity(0.25) : GB.yellow, in: Capsule())
    }
}

/// The last drive on a map: the app's saved picture when there is one, else the route
/// drawn on a plain dark ground.
struct WidgetRouteMap: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        if let last = snapshot.lastDrive, let map = WidgetMapStore.read(for: last.startDate) {
            ZStack {
                Image(uiImage: map.image).resizable()
                WidgetRouteLine(points: map.points)
            }
            .aspectRatio(1, contentMode: .fill)
        } else if let flat = snapshot.lastRoute, flat.count >= 4 {
            WidgetRouteLine(points: Self.project(flat))
                .padding(16)
                .background(GB.mapLand)
        } else {
            GB.mapLand.overlay {
                Image(systemName: "map").font(.system(size: 22, weight: .semibold)).foregroundStyle(GB.dim)
            }
        }
    }

    /// Flat lat/lon to unit points, same scale both ways, centred.
    static func project(_ flat: [Double]) -> [CGPoint] {
        var lats: [Double] = [], lons: [Double] = []
        var i = 0
        while i + 1 < flat.count { lats.append(flat[i]); lons.append(flat[i + 1]); i += 2 }
        guard let minLat = lats.min(), let maxLat = lats.max(), let minLon = lons.min(), let maxLon = lons.max() else { return [] }
        let k = cos((minLat + maxLat) / 2 * .pi / 180)
        let w = max((maxLon - minLon) * k, 1e-6), h = max(maxLat - minLat, 1e-6)
        let side = max(w, h)
        let ox = (side - w) / 2, oy = (side - h) / 2
        return zip(lats, lons).map { lat, lon in
            CGPoint(x: ((lon - minLon) * k + ox) / side, y: ((maxLat - lat) + oy) / side)
        }
    }
}

/// Route line in unit coordinates: dark casing, paper line, green ring start, yellow dot end.
struct WidgetRouteLine: View {
    let points: [CGPoint]

    var body: some View {
        GeometryReader { geo in
            let pts = points.map { CGPoint(x: $0.x * geo.size.width, y: $0.y * geo.size.height) }
            ZStack {
                Path { p in p.addLines(pts) }
                    .stroke(Color(hex: 0x0A0C0D), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                Path { p in p.addLines(pts) }
                    .stroke(GB.paper, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                if let s = pts.first {
                    Circle().fill(GB.asphalt).overlay(Circle().stroke(GB.greenInk, lineWidth: 2.5))
                        .frame(width: 11, height: 11).position(s)
                }
                if let e = pts.last {
                    Circle().fill(GB.yellow).overlay(Circle().stroke(GB.asphalt, lineWidth: 2))
                        .frame(width: 12, height: 12).position(e)
                }
            }
        }
    }
}

/// Seven stacked bars, one per day, today on the right.
struct WeekBars: View {
    let days: [DayTotal]
    var height: CGFloat = 70

    var body: some View {
        let top = max(days.map(\.miles).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                VStack(spacing: 4) {
                    VStack(spacing: 1.5) {
                        Spacer(minLength: 0)
                        bar(GB.mute.opacity(0.55), d.unsorted, top)
                        bar(GB.yellow, d.personal, top)
                        bar(GB.green, d.business, top)
                        if d.miles == 0 {
                            RoundedRectangle(cornerRadius: 2).fill(GB.raised).frame(height: 3)
                        }
                    }
                    .frame(height: height)
                    Text(d.day, format: .dateTime.weekday(.narrow))
                        .font(GBType.figure(10, bold: i == days.count - 1))
                        .foregroundStyle(i == days.count - 1 ? GB.paper : GB.dim)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private func bar(_ color: Color, _ miles: Double, _ top: Double) -> some View {
        if miles > 0 {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(height: max(3, height * miles / top))
        }
    }
}

/// Twelve thin bars for the year's business value by month; this month in bright green.
struct YearBars: View {
    let snapshot: WidgetSnapshot
    let date: Date
    var height: CGFloat = 44

    var body: some View {
        let cal = Calendar.current
        let year = cal.component(.year, from: date)
        let current = cal.component(.month, from: date)
        let values = (1...12).map { m in snapshot.months.first { $0.year == year && $0.month == m }?.value ?? 0 }
        let top = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<12, id: \.self) { i in
                VStack(spacing: 3) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2).fill(GB.raised).frame(height: height)
                        if values[i] > 0 {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(i + 1 == current ? GB.greenInk : GB.green)
                                .frame(height: max(3, height * values[i] / top))
                        }
                    }
                    .opacity(i + 1 > current ? 0.4 : 1)
                    Text(String("JFMAMJJASOND".dropFirst(i).prefix(1)))
                        .font(GBType.figure(8, bold: i + 1 == current))
                        .foregroundStyle(i + 1 == current ? GB.paper : GB.dim)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

extension Date {
    var monthName: String { formatted(.dateTime.month(.wide)) }
    var shortMonth: String { formatted(.dateTime.month(.abbreviated)) }
}
