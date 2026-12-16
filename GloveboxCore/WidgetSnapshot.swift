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

    static let monthsKept = 14

    static let empty = WidgetSnapshot(generatedAt: .distantPast, months: [], unsortedCount: 0,
                                      unsortedMiles: 0, lastDrive: nil)

    static func build(from drives: [SnapshotDrive], now: Date = .now,
                      calendar: Calendar = .current) -> WidgetSnapshot {
        var byMonth: [Int: MonthTotal] = [:]
        var unsortedCount = 0
        var unsortedMiles = 0.0
        var last: SnapshotDrive?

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
            })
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
