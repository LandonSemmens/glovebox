import Foundation

/// A drive reduced to what the widgets need. The app builds these from SwiftData.
struct SnapshotDrive: Equatable {
    var startDate: Date
    var endDate: Date
    var startName: String
    var endName: String
    var miles: Double
    /// "unsorted", "business" or "personal".
    var classification: String
    /// Dollars if business (miles times the rate of the drive's date), else 0.
    var value: Double
    var deleted: Bool = false
    /// Flat [lat, lon, ...] route, used only for the last drive's map widget.
    var route: [Double] = []
}

/// Miles by kind for one calendar day (the week widget's bars).
struct DayTotal: Codable, Equatable {
    var day: Date
    var business: Double = 0
    var personal: Double = 0
    var unsorted: Double = 0
    var value: Double = 0
    var miles: Double { business + personal + unsorted }
}

/// Totals for one calendar month.
struct MonthTotal: Codable, Equatable {
    var year: Int
    var month: Int
    var miles: Double = 0
    var businessMiles: Double = 0
    var value: Double = 0
}

struct LastDrive: Codable, Equatable {
    var startDate: Date
    var endDate: Date
    var startName: String
    var endName: String
    var miles: Double
    var classification: String
    var value: Double
}

/// Everything the widgets show, written by the app into the App Group and read by the
/// extension. Months are kept so a widget can roll over to the next month on its own.
struct WidgetSnapshot: Codable, Equatable {
    var generatedAt: Date
    var months: [MonthTotal]
    var unsortedCount: Int
    var unsortedMiles: Double
    var lastDrive: LastDrive?
    // Added with the redesign. Optional so a snapshot saved by an older build still decodes.
    /// The last 7 days, oldest first, today last.
    var days: [DayTotal]? = nil
    /// What the drives waiting in To sort would be worth if they were all business.
    var unsortedValue: Double? = nil
    /// The last drive's route, thinned to at most `routePointsKept` points, flat [lat, lon, ...].
    var lastRoute: [Double]? = nil
    /// The newest finished drive still waiting in To sort (the widget's Business / Personal buttons).
    var nextToSort: LastDrive? = nil

    static let monthsKept = 14
    static let daysKept = 7
    static let routePointsKept = 120

    static let empty = WidgetSnapshot(generatedAt: .distantPast, months: [], unsortedCount: 0,
                                      unsortedMiles: 0, lastDrive: nil)

    static func build(from drives: [SnapshotDrive], now: Date = .now,
                      calendar: Calendar = .current) -> WidgetSnapshot {
        var byMonth: [Int: MonthTotal] = [:]
        var unsortedCount = 0
        var unsortedMiles = 0.0
        var unsortedValue = 0.0
        var last: SnapshotDrive?
        var newestUnsorted: SnapshotDrive?
        let today = calendar.startOfDay(for: now)
        var days: [DayTotal] = (0..<daysKept).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today).map { DayTotal(day: $0) }
        }

        for d in drives where !d.deleted {
            let c = calendar.dateComponents([.year, .month], from: d.startDate)
            guard let y = c.year, let m = c.month else { continue }
            let key = y * 12 + (m - 1)
            var t = byMonth[key] ?? MonthTotal(year: y, month: m)
            t.miles += d.miles
            if d.classification == "business" {
                t.businessMiles += d.miles
                t.value += d.value
            }
            byMonth[key] = t
            if d.classification == "unsorted" {
                unsortedCount += 1
                unsortedMiles += d.miles
                unsortedValue += d.miles * MileageRates.rate(on: d.startDate, calendar: calendar)
                if d.endDate <= now, newestUnsorted == nil || d.startDate > newestUnsorted!.startDate { newestUnsorted = d }
            }
            let dayStart = calendar.startOfDay(for: d.startDate)
            if let i = days.firstIndex(where: { $0.day == dayStart }) {
                switch d.classification {
                case "business": days[i].business += d.miles; days[i].value += d.value
                case "personal": days[i].personal += d.miles
                default: days[i].unsorted += d.miles
                }
            }
            if d.endDate <= now, last == nil || d.startDate > last!.startDate { last = d }
        }

        // Keep the newest months, oldest first, and always include the current one.
        let nowC = calendar.dateComponents([.year, .month], from: now)
        if let y = nowC.year, let m = nowC.month, byMonth[y * 12 + (m - 1)] == nil {
            byMonth[y * 12 + (m - 1)] = MonthTotal(year: y, month: m)
        }
        let months = byMonth.keys.sorted().suffix(monthsKept).compactMap { byMonth[$0] }

        return WidgetSnapshot(
            generatedAt: now,
            months: months,
            unsortedCount: unsortedCount,
            unsortedMiles: unsortedMiles,
            lastDrive: last.map {
                LastDrive(startDate: $0.startDate, endDate: $0.endDate, startName: $0.startName,
                          endName: $0.endName, miles: $0.miles, classification: $0.classification,
                          value: $0.value)
            },
            days: days,
            unsortedValue: unsortedValue,
            lastRoute: last.map { thin($0.route, to: routePointsKept) },
            nextToSort: newestUnsorted.map {
                LastDrive(startDate: $0.startDate, endDate: $0.endDate, startName: $0.startName,
                          endName: $0.endName, miles: $0.miles, classification: $0.classification,
                          value: $0.miles * MileageRates.rate(on: $0.startDate, calendar: calendar))
            })
    }

    /// Every n-th point of a flat [lat, lon, ...] list so at most `count` points remain;
    /// the first and last points are always kept.
    static func thin(_ flat: [Double], to count: Int) -> [Double] {
        let n = flat.count / 2
        guard n > count, count >= 2 else { return Array(flat.prefix(n * 2)) }
        var out: [Double] = []
        out.reserveCapacity(count * 2)
        for k in 0..<count {
            let i = Int((Double(k) * Double(n - 1) / Double(count - 1)).rounded())
            out.append(flat[i * 2])
            out.append(flat[i * 2 + 1])
        }
        return out
    }

    /// Year-to-date totals from the kept months.
    func year(containing date: Date, calendar: Calendar = .current) -> MonthTotal {
        let y = calendar.component(.year, from: date)
        var t = MonthTotal(year: y, month: 0)
        for m in months where m.year == y {
            t.miles += m.miles
            t.businessMiles += m.businessMiles
            t.value += m.value
        }
        return t
    }

    /// Totals of the month `date` falls in (zeros when the app saved nothing for it).
    func month(containing date: Date, calendar: Calendar = .current) -> MonthTotal {
        let c = calendar.dateComponents([.year, .month], from: date)
        let y = c.year ?? 0, m = c.month ?? 0
        return months.first { $0.year == y && $0.month == m } ?? MonthTotal(year: y, month: m)
    }

    /// First moment of the month after `date`; widgets schedule an entry there.
    static func startOfNextMonth(after date: Date, calendar: Calendar = .current) -> Date? {
        guard let start = calendar.dateInterval(of: .month, for: date)?.start else { return nil }
        return calendar.date(byAdding: .month, value: 1, to: start)
    }
}

/// Short text shared by the widgets.
enum WidgetText {
    static func miles(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.0f", m) : String(format: "%.1f", m)
    }

    static func money(_ v: Double) -> String {
        v >= 1000 ? String(format: "$%.0f", v) : String(format: "$%.2f", v)
    }

    /// "Home to Office", falling back to what is known.
    static func route(start: String, end: String) -> String {
        switch (start.isEmpty, end.isEmpty) {
        case (false, false): return "\(start) to \(end)"
        case (false, true): return "From \(start)"
        case (true, false): return "To \(end)"
        case (true, true): return "Drive"
        }
    }

    static func toSortLabel(_ n: Int) -> String { n == 0 ? "All sorted" : "\(n) to sort" }
}
