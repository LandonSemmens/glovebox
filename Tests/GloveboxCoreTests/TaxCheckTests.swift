import XCTest
@testable import GloveboxCore

final class TaxCheckTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func at(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func drive(_ date: Date, _ kind: String, plain: Bool = false, detail: Bool = true,
                       dest: Bool = true, vehicle: String = "Civic") -> TaxCheckDrive {
        TaxCheckDrive(start: date, kind: kind, plainPurpose: plain, hasDetail: detail, hasDestination: dest, vehicle: vehicle)
    }

    func testYearIsLastYearDuringFilingSeason() {
        XCTAssertEqual(TaxCheck.year(for: at(2027, 3, 10), calendar: cal), 2026)
        XCTAssertEqual(TaxCheck.year(for: at(2027, 5, 1), calendar: cal), 2027)
        XCTAssertEqual(TaxCheck.year(for: at(2026, 12, 18), calendar: cal), 2026)
    }

    func testCountsOnlyThatYearsDrives() {
        let drives = [
            drive(at(2026, 3, 1), "unsorted"),
            drive(at(2025, 3, 1), "unsorted"),                    // other year
            drive(at(2026, 4, 1), "business", plain: true, detail: false),
            drive(at(2026, 4, 2), "business", plain: true, detail: true),   // a note explains it
            drive(at(2026, 4, 3), "business", dest: false),
            drive(at(2026, 4, 4), "personal", plain: true, detail: false, dest: false),
        ]
        let c = TaxCheck.build(year: 2026, drives: drives, readings: [], now: at(2026, 6, 1), calendar: cal)
        let byKind = Dictionary(uniqueKeysWithValues: c.items.map { ($0.kind, $0) })
        XCTAssertEqual(byKind[.unsorted]?.count, 1)
        XCTAssertEqual(byKind[.purpose]?.count, 1)
        XCTAssertEqual(byKind[.destination]?.count, 1)
        XCTAssertEqual(byKind[.startOdometer]?.vehicles, ["Civic"])
        XCTAssertNil(byKind[.endOdometer], "not due before December")
        XCTAssertEqual(c.problems, 4)
    }

    func testOdometerReadingsNearNewYearCount() {
        let drives = [drive(at(2026, 5, 1), "business"), drive(at(2026, 5, 2), "business", vehicle: "Truck")]
        let readings = [TaxCheckReading(vehicle: "Civic", date: at(2025, 12, 28)),
                        TaxCheckReading(vehicle: "Civic", date: at(2027, 1, 2)),
                        TaxCheckReading(vehicle: "Truck", date: at(2026, 3, 15))]   // too late for Jan 1
        let c = TaxCheck.build(year: 2026, drives: drives, readings: readings, now: at(2026, 12, 18), calendar: cal)
        let byKind = Dictionary(uniqueKeysWithValues: c.items.map { ($0.kind, $0) })
        XCTAssertEqual(byKind[.startOdometer]?.vehicles, ["Truck"])
        XCTAssertEqual(byKind[.endOdometer]?.vehicles, ["Truck"])
    }

    func testAllGood() {
        let c = TaxCheck.build(year: 2026, drives: [drive(at(2026, 5, 1), "business", vehicle: "")],
                               readings: [], now: at(2026, 6, 1), calendar: cal)
        XCTAssertEqual(c.problems, 0)
        XCTAssertEqual(c.items.count, 3, "no vehicle named, so no odometer rows")
    }
}
