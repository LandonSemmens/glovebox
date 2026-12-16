import Foundation

// Pure logic behind the mileage reports: rates by date, date ranges, report rows and totals,
// CSV text, file names and the monthly auto-save schedule. No UIKit, no SwiftData, so it is
// unit tested by `swift test` in CI. The PDF drawing lives in the app (Glovebox/Reports).

/// Zero-padded integer, without String(format:) so Int arguments never need a C type.
func zeroPad(_ n: Int, _ width: Int) -> String {
    let d = String(abs(n))
    return (n < 0 ? "-" : "") + String(repeating: "0", count: max(0, width - d.count)) + d
}

// MARK: - IRS rates

enum MileageRates {
    /// One row per change of the IRS business rate. `milli` is thousandths of a dollar per mile
    /// (725 = 72.5 cents), so money math stays in whole numbers.
    struct Entry { var year: Int; var month: Int; var day: Int; var milli: Int }

    static let table: [Entry] = [
        Entry(year: 2022, month: 1, day: 1, milli: 585),
        Entry(year: 2022, month: 7, day: 1, milli: 625),
        Entry(year: 2023, month: 1, day: 1, milli: 655),
        Entry(year: 2024, month: 1, day: 1, milli: 670),
        Entry(year: 2025, month: 1, day: 1, milli: 700),
        Entry(year: 2026, month: 1, day: 1, milli: 725),
        Entry(year: 2026, month: 7, day: 1, milli: 760),
    ]

    /// Rate in thousandths of a dollar in force on `date` (the newest entry that has started).
    static func rateMilli(on date: Date, calendar: Calendar = .current) -> Int {
        var result = table[0].milli
        for e in table {
            guard let start = calendar.date(from: DateComponents(year: e.year, month: e.month, day: e.day)) else { continue }
            if date >= start { result = e.milli }
        }
        return result
    }

    /// US IRS business rate in dollars per mile, applied by drive date.
    static func rate(on date: Date, calendar: Calendar = .current) -> Double {
        Double(rateMilli(on: date, calendar: calendar)) / 1000
    }
}

// MARK: - Months and ranges

/// A calendar month, e.g. December 2026.
struct MonthKey: Equatable, Hashable, Comparable, Codable {
    var year: Int
    var month: Int

    /// Months since year 0, so months can be counted and compared.
    var index: Int { year * 12 + (month - 1) }

    init(year: Int, month: Int) { self.year = year; self.month = month }
    init(index: Int) { self.init(year: index / 12, month: index % 12 + 1) }
    init(containing date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month], from: date)
        self.init(year: c.year ?? 0, month: c.month ?? 1)
    }

    static func < (a: MonthKey, b: MonthKey) -> Bool { a.index < b.index }

    func adding(_ months: Int) -> MonthKey { MonthKey(index: index + months) }

    /// "2026-11", used in file names.
    var code: String { "\(zeroPad(year, 4))-\(zeroPad(month, 2))" }

    var name: String { "\(ReportFormat.monthNames[month - 1]) \(year)" }

    func start(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? .distantPast
    }
}

/// A span of time: `start` is included, `end` is not.
struct ReportRange: Equatable {
    var start: Date
    var end: Date

    func contains(_ date: Date) -> Bool { date >= start && date < end }

    static func month(_ key: MonthKey, calendar: Calendar = .current) -> ReportRange {
        ReportRange(start: key.start(calendar: calendar), end: key.adding(1).start(calendar: calendar))
    }

    static func year(_ year: Int, calendar: Calendar = .current) -> ReportRange {
        ReportRange(start: MonthKey(year: year, month: 1).start(calendar: calendar),
                    end: MonthKey(year: year + 1, month: 1).start(calendar: calendar))
    }

    /// From the first day through the last day, both included. Swapped dates are put in order.
    static func custom(from: Date, to: Date, calendar: Calendar = .current) -> ReportRange {
        let a = calendar.startOfDay(for: min(from, to))
        let b = calendar.startOfDay(for: max(from, to))
        return ReportRange(start: a, end: calendar.date(byAdding: .day, value: 1, to: b) ?? b)
    }

    /// The months the range touches, oldest first.
    func months(calendar: Calendar = .current) -> [MonthKey] {
        guard end > start else { return [] }
        let first = MonthKey(containing: start, calendar: calendar)
        let last = MonthKey(containing: end.addingTimeInterval(-1), calendar: calendar)
        return (first.index...last.index).map { MonthKey(index: $0) }
    }

    /// "December 2026", "2026" or "Dec 1, 2026 to Dec 15, 2026".
    func label(calendar: Calendar = .current) -> String {
        let ms = months(calendar: calendar)
        guard let first = ms.first, let last = ms.last else { return "No dates" }
        if self == ReportRange.month(first, calendar: calendar) { return first.name }
        if first.month == 1, last.month == 12, first.year == last.year, self == ReportRange.year(first.year, calendar: calendar) {
            return String(first.year)
        }
        let lastDay = calendar.date(byAdding: .day, value: -1, to: end) ?? end
        return "\(ReportFormat.longDate(start, calendar: calendar)) to \(ReportFormat.longDate(lastDay, calendar: calendar))"
    }
}

/// The quick choices on the report screen.
enum ReportPreset: String, CaseIterable, Identifiable {
    case thisMonth, lastMonth, thisYear, lastYear, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .thisMonth: return "This month"
        case .lastMonth: return "Last month"
        case .thisYear: return "This year"
        case .lastYear: return "Last year"
        case .custom: return "Custom dates"
        }
    }

    /// `custom` needs the two dates the person picked.
    func range(now: Date, customFrom: Date, customTo: Date, calendar: Calendar = .current) -> ReportRange {
        let this = MonthKey(containing: now, calendar: calendar)
        switch self {
        case .thisMonth: return .month(this, calendar: calendar)
        case .lastMonth: return .month(this.adding(-1), calendar: calendar)
        case .thisYear: return .year(this.year, calendar: calendar)
        case .lastYear: return .year(this.year - 1, calendar: calendar)
        case .custom: return .custom(from: customFrom, to: customTo, calendar: calendar)
        }
    }
}

// MARK: - Drives, rows and totals

enum LogKind: String {
    case business, personal, unsorted
    init(raw: String) { self = LogKind(rawValue: raw) ?? .unsorted }
    var label: String { rawValue.capitalized }
}

/// A drive reduced to what reports and summaries need. The app builds these from SwiftData.
struct LogDrive: Equatable {
    var startDate: Date
    var endDate: Date
    var startName: String
    var endName: String
    var miles: Double
    var kind: LogKind
    var purpose: String = ""
    var client: String = ""
    var vehicle: String = ""
    var notes: String = ""
    var parking: Double = 0
    var tolls: Double = 0
    var gas: Double = 0
    var otherExpenses: Double = 0
    /// Miles already include the return leg; the "To" column says so.
    var roundTrip: Bool = false
}

enum ReportScope: String, CaseIterable, Identifiable {
    case business, all
    var id: String { rawValue }
    var title: String { self == .business ? "Business drives only" : "All drives" }
}

struct ReportRow: Equatable {
    var date: Date
    var endDate: Date
    var from: String
    var to: String
    var kind: LogKind
    var purpose: String
    var client: String
    var vehicle: String
    var notes: String
    /// Miles in tenths (123 = 12.3 mi). Rounded per drive so printed columns add up.
    var milesTenths: Int
    /// Thousandths of a dollar per mile; 0 for drives that are not business.
    var rateMilli: Int
    var valueCents: Int
    var parkingCents: Int
    var tollsCents: Int
    var gasCents: Int = 0
    var otherCents: Int = 0
    var roundTrip: Bool = false
    var expenseCents: Int { parkingCents + tollsCents + gasCents + otherCents }
}

struct ReportTotals: Equatable {
    var drives = 0
    var milesTenths = 0
    var businessMilesTenths = 0
    var personalMilesTenths = 0
    var unsortedMilesTenths = 0
    var valueCents = 0
    var parkingCents = 0
    var tollsCents = 0
    var gasCents = 0
    var otherCents = 0
    var expenseCents: Int { parkingCents + tollsCents + gasCents + otherCents }
}

struct MonthSubtotal: Equatable {
    var month: MonthKey
    var drives = 0
    var milesTenths = 0
    var valueCents = 0
}

struct MileageReport: Equatable {
    var range: ReportRange
    var scope: ReportScope
    var rows: [ReportRow]
    var totals: ReportTotals
    var months: [MonthSubtotal]
    /// Per-client drives, miles and value (empty when no drive in the report has a client).
    var clients: [ClientSubtotal] = []
    /// Per-vehicle drives, miles, value, expenses and odometer reading (empty when no drive names a vehicle).
    var vehicles: [VehicleSubtotal] = []
    /// Unsorted drives in the range that a business-only report leaves out.
    var leftOutUnsorted: Int
    var generatedAt: Date

    static func build(drives: [LogDrive], range: ReportRange, scope: ReportScope, odometers: [OdometerEntry] = [],
                      generatedAt: Date = .now, calendar: Calendar = .current) -> MileageReport {
        let inRange = drives
            .filter { range.contains($0.startDate) }
            .sorted { $0.startDate == $1.startDate ? $0.endDate < $1.endDate : $0.startDate < $1.startDate }

        var rows: [ReportRow] = []
        var totals = ReportTotals()
        var byMonth: [Int: MonthSubtotal] = [:]
        var leftOut = 0

        for d in inRange {
            if scope == .business, d.kind != .business {
                if d.kind == .unsorted { leftOut += 1 }
                continue
            }
            let tenths = max(0, Int((d.miles * 10).rounded()))
            let milli = d.kind == .business ? MileageRates.rateMilli(on: d.startDate, calendar: calendar) : 0
            // tenths of a mile x thousandths of a dollar = hundredths of a cent; /100 gives cents.
            let cents = (tenths * milli + 50) / 100
            let row = ReportRow(
                date: d.startDate, endDate: d.endDate,
                from: d.startName, to: d.roundTrip ? RoundTrip.label(d.endName) : d.endName, kind: d.kind, purpose: d.purpose,
                client: d.client, vehicle: d.vehicle, notes: d.notes,
                milesTenths: tenths, rateMilli: milli, valueCents: cents,
                parkingCents: ExpenseTotals.cents(d.parking), tollsCents: ExpenseTotals.cents(d.tolls),
                gasCents: ExpenseTotals.cents(d.gas), otherCents: ExpenseTotals.cents(d.otherExpenses), roundTrip: d.roundTrip)
            rows.append(row)

            totals.drives += 1
            totals.milesTenths += tenths
            totals.valueCents += cents
            totals.parkingCents += row.parkingCents
            totals.tollsCents += row.tollsCents
            totals.gasCents += row.gasCents
            totals.otherCents += row.otherCents
            switch d.kind {
            case .business: totals.businessMilesTenths += tenths
            case .personal: totals.personalMilesTenths += tenths
            case .unsorted: totals.unsortedMilesTenths += tenths
            }

            let key = MonthKey(containing: d.startDate, calendar: calendar)
            var m = byMonth[key.index] ?? MonthSubtotal(month: key)
            m.drives += 1
            m.milesTenths += tenths
            m.valueCents += cents
            byMonth[key.index] = m
        }

        return MileageReport(range: range, scope: scope, rows: rows, totals: totals,
                             months: byMonth.keys.sorted().compactMap { byMonth[$0] },
                             clients: ClientTotals.build(rows: rows),
                             vehicles: VehicleTotals.build(rows: rows, odometers: odometers, range: range),
                             leftOutUnsorted: leftOut, generatedAt: generatedAt)
    }
}

// MARK: - Text formatting (no locale, so output is the same on every phone and in tests)

enum ReportFormat {
    static let monthNames = ["January", "February", "March", "April", "May", "June", "July",
                             "August", "September", "October", "November", "December"]

    private static func parts(_ date: Date, _ calendar: Calendar) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }

    /// "12/03/2026"
    static func usDate(_ date: Date, calendar: Calendar = .current) -> String {
        let c = parts(date, calendar)
        return "\(zeroPad(c.month ?? 1, 2))/\(zeroPad(c.day ?? 1, 2))/\(zeroPad(c.year ?? 0, 4))"
    }

    /// "2026-12-03"
    static func isoDate(_ date: Date, calendar: Calendar = .current) -> String {
        let c = parts(date, calendar)
        return "\(zeroPad(c.year ?? 0, 4))-\(zeroPad(c.month ?? 1, 2))-\(zeroPad(c.day ?? 1, 2))"
    }

    /// "Dec 3, 2026"
    static func longDate(_ date: Date, calendar: Calendar = .current) -> String {
        let c = parts(date, calendar)
        return "\(monthNames[(c.month ?? 1) - 1].prefix(3)) \(c.day ?? 1), \(c.year ?? 0)"
    }

    /// "3:05 PM"
    static func time(_ date: Date, calendar: Calendar = .current) -> String {
        let c = parts(date, calendar)
        let h = c.hour ?? 0
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12):\(zeroPad(c.minute ?? 0, 2)) \(h < 12 ? "AM" : "PM")"
    }

    /// Inserts thousands commas into a run of digits.
    static func grouped(_ n: Int) -> String {
        var digits = String(abs(n))
        var out = ""
        while digits.count > 3 {
            out = "," + digits.suffix(3) + out
            digits = String(digits.dropLast(3))
        }
        return (n < 0 ? "-" : "") + digits + out
    }

    /// 1234 -> "123.4"
    static func miles(tenths: Int) -> String {
        "\(grouped(tenths / 10)).\(abs(tenths) % 10)"
    }

    /// 123456 -> "$1,234.56"
    static func money(cents: Int) -> String {
        "$\(grouped(cents / 100)).\(zeroPad(abs(cents) % 100, 2))"
    }

    /// 725 -> "$0.725"
    static func rate(milli: Int) -> String {
        "$\(milli / 1000).\(zeroPad(milli % 1000, 3))"
    }
}

// MARK: - CSV

enum CSV {
    /// Quotes a field when it holds a comma, quote or line break (RFC 4180).
    static func escape(_ field: String) -> String {
        if field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    /// Free text typed by a person (place names, notes). A leading = + - @ would run as a
    /// formula when the file is opened in Excel or Sheets, so it gets a leading apostrophe.
    static func text(_ field: String) -> String {
        if let first = field.first, "=+-@\t".contains(first) { return escape("'" + field) }
        return escape(field)
    }

    static let newline = "\r\n"
}

enum ReportCSV {
    static let header = ["Date", "Start time", "From", "To", "Type", "Purpose", "Client", "Vehicle",
                         "Miles", "Rate ($/mi)", "Value ($)", "Parking ($)", "Tolls ($)", "Gas ($)", "Other ($)", "Notes"]

    private static func dollars(_ cents: Int) -> String { "\(cents / 100).\(zeroPad(cents % 100, 2))" }
    private static func miles(_ tenths: Int) -> String { "\(tenths / 10).\(tenths % 10)" }

    static func make(_ report: MileageReport, calendar: Calendar = .current) -> String {
        var lines = [header.map(CSV.escape).joined(separator: ",")]
        for r in report.rows {
            let fields = [
                CSV.escape(ReportFormat.isoDate(r.date, calendar: calendar)),
                CSV.escape(ReportFormat.time(r.date, calendar: calendar)),
                CSV.text(r.from), CSV.text(r.to),
                CSV.escape(r.kind.label), CSV.text(r.purpose), CSV.text(r.client), CSV.text(r.vehicle),
                miles(r.milesTenths),
                r.kind == .business ? "\(r.rateMilli / 1000).\(zeroPad(r.rateMilli % 1000, 3))" : "",
                r.kind == .business ? dollars(r.valueCents) : "",
                r.parkingCents == 0 ? "" : dollars(r.parkingCents),
                r.tollsCents == 0 ? "" : dollars(r.tollsCents),
                r.gasCents == 0 ? "" : dollars(r.gasCents),
                r.otherCents == 0 ? "" : dollars(r.otherCents),
                CSV.text(r.notes),
            ]
            lines.append(fields.joined(separator: ","))
        }
        let t = report.totals
        let total = ["Total", "", "", "", "", t.drives == 1 ? "1 drive" : "\(t.drives) drives", "", "", miles(t.milesTenths), "", dollars(t.valueCents),
                     t.parkingCents == 0 ? "" : dollars(t.parkingCents), t.tollsCents == 0 ? "" : dollars(t.tollsCents),
                     t.gasCents == 0 ? "" : dollars(t.gasCents), t.otherCents == 0 ? "" : dollars(t.otherCents), ""]
        lines.append(total.map(CSV.escape).joined(separator: ","))
        if !report.clients.isEmpty {
            // Per-client mileage: a blank line, then its own small table under the log.
            lines.append("")
            lines.append(["By client", "Drives", "Miles", "Value ($)"].map(CSV.escape).joined(separator: ","))
            for c in report.clients {
                lines.append([CSV.text(c.name), String(c.drives), miles(c.milesTenths), dollars(c.valueCents)].joined(separator: ","))
            }
        }
        if !report.vehicles.isEmpty {
            lines.append("")
            lines.append(["By vehicle", "Drives", "Miles", "Business miles", "Value ($)", "Expenses ($)", "Odometer", "Odometer date"]
                .map(CSV.escape).joined(separator: ","))
            for v in report.vehicles {
                lines.append([CSV.text(v.name), String(v.drives), miles(v.milesTenths), miles(v.businessMilesTenths),
                              dollars(v.valueCents), dollars(v.expenseCents),
                              v.odometer.map { CSV.escape(OdometerEntry.text($0.reading)) } ?? "",
                              v.odometer.map { ReportFormat.isoDate($0.date, calendar: calendar) } ?? ""].joined(separator: ","))
            }
        }
        return lines.joined(separator: CSV.newline) + CSV.newline
    }

    /// UTF-8 with a byte-order mark, so Excel reads accented place names correctly.
    static func data(_ report: MileageReport, calendar: Calendar = .current) -> Data {
        Data([0xEF, 0xBB, 0xBF]) + Data(make(report, calendar: calendar).utf8)
    }
}

// MARK: - File names

enum ReportNaming {
    /// "Glovebox mileage 2026-11" for a month, "Glovebox mileage 2026" for a year,
    /// "Glovebox mileage 2026-12-01 to 2026-12-15" for anything else. Add ".pdf" or ".csv".
    static func baseName(for range: ReportRange, scope: ReportScope = .business, calendar: Calendar = .current) -> String {
        let ms = range.months(calendar: calendar)
        var name = "Glovebox mileage "
        if let first = ms.first, range == .month(first, calendar: calendar) {
            name += first.code
        } else if let first = ms.first, range == .year(first.year, calendar: calendar) {
            name += String(first.year)
        } else {
            let lastDay = calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.end
            name += "\(ReportFormat.isoDate(range.start, calendar: calendar)) to \(ReportFormat.isoDate(lastDay, calendar: calendar))"
        }
        return scope == .all ? name + " (all drives)" : name
    }
}

// MARK: - Monthly auto-save schedule

enum ReportSchedule {
    /// How many missed months are caught up at most (a phone left alone for a year does not
    /// suddenly write twelve reports).
    static let maxCatchUp = 3

    /// Finished months that still need a saved report, oldest first. `lastSaved` is the newest
    /// month already written (nil if none). The month in progress is never due.
    static func dueMonths(now: Date, lastSaved: MonthKey?, calendar: Calendar = .current) -> [MonthKey] {
        let newestFinished = MonthKey(containing: now, calendar: calendar).adding(-1)
        guard let last = lastSaved else { return [newestFinished] }
        guard last < newestFinished else { return [] }
        let oldest = max(last.adding(1).index, newestFinished.index - maxCatchUp + 1)
        return (oldest...newestFinished.index).map { MonthKey(index: $0) }
    }

    /// When to ask iOS for the next background refresh: an hour into the first of next month.
    static func nextRunDate(after now: Date, calendar: Calendar = .current) -> Date {
        let thisMonth = MonthKey(containing: now, calendar: calendar)
        let first = thisMonth.adding(1).start(calendar: calendar)
        return calendar.date(byAdding: .hour, value: 1, to: first) ?? first
    }
}
