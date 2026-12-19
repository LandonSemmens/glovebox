import Foundation

/// The IRS rates for the non-business uses that can still be deducted: medical care,
/// military moves and charity work (IRS Notice 2026-10 and the July 1, 2026 update).
/// Commuting and other personal driving have no rate.
enum DeductibleUse: String, CaseIterable {
    case business, medical, moving, charity

    /// Which rate a purpose earns, by kind and name. Built-in personal purposes "Medical",
    /// "Moving" and "Charity" earn their own rates; every business purpose earns the business rate.
    static func of(purposeName: String, isBusiness: Bool) -> DeductibleUse? {
        if isBusiness { return .business }
        switch purposeName.lowercased() {
        case "medical": return .medical
        case "moving": return .moving
        case "charity": return .charity
        default: return nil
        }
    }

    /// Thousandths of a dollar per mile, newest change last.
    private static let medicalTable: [MileageRates.Entry] = [
        MileageRates.Entry(year: 2022, month: 1, day: 1, milli: 180),
        MileageRates.Entry(year: 2022, month: 7, day: 1, milli: 220),
        MileageRates.Entry(year: 2023, month: 1, day: 1, milli: 220),
        MileageRates.Entry(year: 2024, month: 1, day: 1, milli: 210),
        MileageRates.Entry(year: 2025, month: 1, day: 1, milli: 210),
        MileageRates.Entry(year: 2026, month: 1, day: 1, milli: 205),
        MileageRates.Entry(year: 2026, month: 7, day: 1, milli: 235),
    ]

    func rateMilli(on date: Date, calendar: Calendar = .current) -> Int {
        switch self {
        case .business:
            return MileageRates.rateMilli(on: date, calendar: calendar)
        case .charity:
            return 140 // set by law, unchanged since 1998
        case .medical, .moving:
            var result = Self.medicalTable[0].milli
            for e in Self.medicalTable {
                guard let start = calendar.date(from: DateComponents(year: e.year, month: e.month, day: e.day)) else { continue }
                if date >= start { result = e.milli }
            }
            return result
        }
    }

    /// Dollars per mile on `date`.
    func rate(on date: Date, calendar: Calendar = .current) -> Double {
        Double(rateMilli(on: date, calendar: calendar)) / 1000
    }
}

/// What one purpose's drives are worth at its IRS rate, for the year so far and this month.
struct PurposeValue: Equatable, Identifiable {
    var name: String
    var isBusiness: Bool
    var use: DeductibleUse?
    var yearMilesTenths: Int = 0
    var yearCents: Int = 0
    var monthMilesTenths: Int = 0
    var monthCents: Int = 0
    var drives: Int = 0
    var id: String { (isBusiness ? "b:" : "p:") + name }

    /// One sorted drive: its purpose, kind, date and miles.
    struct Input {
        var purpose: String
        var isBusiness: Bool
        var date: Date
        var miles: Double
        init(purpose: String, isBusiness: Bool, date: Date, miles: Double) {
            self.purpose = purpose; self.isBusiness = isBusiness; self.date = date; self.miles = miles
        }
    }

    /// Totals per purpose for the year containing `now`, most valuable first, then by miles.
    /// `known` lists purposes to include even with no drives (name, isBusiness).
    static func build(_ drives: [Input], known: [(String, Bool)] = [], now: Date = .now,
                      calendar: Calendar = .current) -> [PurposeValue] {
        let year = ReportRange.year(calendar.component(.year, from: now), calendar: calendar)
        let month = ReportRange.month(MonthKey(containing: now, calendar: calendar), calendar: calendar)
        var rows: [String: PurposeValue] = [:]
        func key(_ n: String, _ b: Bool) -> String { (b ? "b:" : "p:") + n }
        for (n, b) in known {
            rows[key(n, b)] = PurposeValue(name: n, isBusiness: b, use: DeductibleUse.of(purposeName: n, isBusiness: b))
        }
        for d in drives where year.contains(d.date) {
            let name = d.purpose.isEmpty ? (d.isBusiness ? "Business" : "Personal") : d.purpose
            let k = key(name, d.isBusiness)
            var row = rows[k] ?? PurposeValue(name: name, isBusiness: d.isBusiness,
                                              use: DeductibleUse.of(purposeName: name, isBusiness: d.isBusiness))
            let tenths = Int((d.miles * 10).rounded())
            // Cents from tenths of a mile and thousandths of a dollar: tenths × milli / 100.
            let cents = row.use.map { (tenths * $0.rateMilli(on: d.date, calendar: calendar) + 50) / 100 } ?? 0
            row.yearMilesTenths += tenths
            row.yearCents += cents
            row.drives += 1
            if month.contains(d.date) {
                row.monthMilesTenths += tenths
                row.monthCents += cents
            }
            rows[k] = row
        }
        return rows.values.sorted {
            if $0.yearCents != $1.yearCents { return $0.yearCents > $1.yearCents }
            if $0.yearMilesTenths != $1.yearMilesTenths { return $0.yearMilesTenths > $1.yearMilesTenths }
            return $0.name < $1.name
        }
    }
}
