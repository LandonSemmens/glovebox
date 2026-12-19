import Foundation

/// One drive as the tax-time check sees it.
struct TaxCheckDrive: Equatable {
    var start: Date
    /// "business", "personal" or "unsorted".
    var kind: String
    /// The purpose is missing or only the built-in "Business".
    var plainPurpose: Bool
    /// A client or a note says why the trip was made.
    var hasDetail: Bool
    var hasDestination: Bool
    /// The vehicle's name, "" when none.
    var vehicle: String
}

struct TaxCheckReading: Equatable {
    var vehicle: String
    var date: Date
}

/// Before filing: is every drive sorted, does every business drive say where and why, and is
/// there an odometer reading at both ends of the year for each vehicle used for business?
/// (The IRS asks for each drive's date, miles, destination and purpose, and each vehicle's
/// total miles for the year.)
struct TaxCheck: Equatable {
    enum Kind: String, CaseIterable {
        case unsorted, purpose, destination, startOdometer, endOdometer
    }

    struct Item: Equatable, Identifiable {
        var kind: Kind
        /// Drives that need a look (drive items).
        var count = 0
        /// Vehicles missing a reading (odometer items).
        var vehicles: [String] = []
        var id: String { kind.rawValue }
        var ok: Bool { count == 0 && vehicles.isEmpty }
    }

    var year: Int
    var items: [Item]
    var problems: Int { items.filter { !$0.ok }.count }

    /// Last year through April (filing season), then this year.
    static func year(for now: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month], from: now)
        let y = c.year ?? 2026
        return (c.month ?? 12) <= 4 ? y - 1 : y
    }

    /// The drives a drive item points at.
    static func matches(_ d: TaxCheckDrive, _ kind: Kind, year: Int, calendar: Calendar = .current) -> Bool {
        guard calendar.component(.year, from: d.start) == year else { return false }
        switch kind {
        case .unsorted: return d.kind == "unsorted"
        case .purpose: return d.kind == "business" && d.plainPurpose && !d.hasDetail
        case .destination: return d.kind == "business" && !d.hasDestination
        case .startOdometer, .endOdometer: return false
        }
    }

    static func build(year: Int, drives: [TaxCheckDrive], readings: [TaxCheckReading], now: Date,
                      calendar: Calendar = .current) -> TaxCheck {
        func count(_ k: Kind) -> Int { drives.filter { matches($0, k, year: year, calendar: calendar) }.count }
        var items = [Item(kind: .unsorted, count: count(.unsorted)),
                     Item(kind: .purpose, count: count(.purpose)),
                     Item(kind: .destination, count: count(.destination))]

        let vehicles = Set(drives.filter {
            $0.kind == "business" && !$0.vehicle.isEmpty && calendar.component(.year, from: $0.start) == year
        }.map(\.vehicle)).sorted()
        guard !vehicles.isEmpty,
              let jan1 = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let nextJan1 = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else {
            return TaxCheck(year: year, items: items)
        }
        // A reading within a month either side of New Year's Day counts.
        func window(_ day: Date) -> ClosedRange<Date> {
            (calendar.date(byAdding: .day, value: -31, to: day) ?? day)...(calendar.date(byAdding: .day, value: 31, to: day) ?? day)
        }
        func missing(at day: Date) -> [String] {
            let w = window(day)
            return vehicles.filter { v in !readings.contains { $0.vehicle == v && w.contains($0.date) } }
        }
        items.append(Item(kind: .startOdometer, vehicles: missing(at: jan1)))
        // The end-of-year reading only matters once December has started.
        if now >= (calendar.date(byAdding: .month, value: -1, to: nextJan1) ?? nextJan1) {
            items.append(Item(kind: .endOdometer, vehicles: missing(at: nextJan1)))
        }
        return TaxCheck(year: year, items: items)
    }
}
