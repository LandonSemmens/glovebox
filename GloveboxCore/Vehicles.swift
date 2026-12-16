import Foundation

// Per-vehicle report totals and odometer readings (Phase 7).

/// One odometer reading, e.g. the photo taken on January 1st.
struct OdometerEntry: Equatable {
    var vehicle: String
    var date: Date
    var reading: Double

    /// 45210.0 -> "45,210", 45210.4 -> "45,210.4"
    static func text(_ reading: Double) -> String {
        let tenths = Int((reading * 10).rounded())
        return tenths % 10 == 0 ? ReportFormat.grouped(tenths / 10) : ReportFormat.miles(tenths: tenths)
    }
}

struct VehicleSubtotal: Equatable {
    var name: String
    var drives = 0
    var milesTenths = 0
    var businessMilesTenths = 0
    var valueCents = 0
    var expenseCents = 0
    /// The reading that goes with this report's dates (see `VehicleTotals.reading`).
    var odometer: OdometerEntry?
}

enum VehicleTotals {
    static let noVehicle = "No vehicle"

    /// The reading for a report: the earliest one taken inside the dates, otherwise the latest
    /// one before them (a January 3rd photo opens a yearly report; a December report shows it too).
    static func reading(for vehicle: String, in range: ReportRange, _ all: [OdometerEntry]) -> OdometerEntry? {
        let mine = all.filter { $0.vehicle == vehicle }
        if let inside = mine.filter({ range.contains($0.date) }).min(by: { $0.date < $1.date }) { return inside }
        return mine.filter { $0.date < range.start }.max(by: { $0.date < $1.date })
    }

    /// Totals per vehicle, most miles first. Empty when no row names a vehicle.
    static func build(rows: [ReportRow], odometers: [OdometerEntry], range: ReportRange) -> [VehicleSubtotal] {
        guard rows.contains(where: { !$0.vehicle.isEmpty }) else { return [] }
        var map: [String: VehicleSubtotal] = [:]
        for r in rows {
            let key = r.vehicle.isEmpty ? noVehicle : r.vehicle
            var v = map[key] ?? VehicleSubtotal(name: key)
            v.drives += 1
            v.milesTenths += r.milesTenths
            if r.kind == .business { v.businessMilesTenths += r.milesTenths }
            v.valueCents += r.valueCents
            v.expenseCents += r.expenseCents
            map[key] = v
        }
        for key in map.keys where key != noVehicle {
            map[key]?.odometer = reading(for: key, in: range, odometers)
        }
        return map.values.sorted { $0.milesTenths == $1.milesTenths ? $0.name < $1.name : $0.milesTenths > $1.milesTenths }
    }
}
