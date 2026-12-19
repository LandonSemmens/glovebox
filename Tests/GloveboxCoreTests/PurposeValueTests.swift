import XCTest
@testable import GloveboxCore

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
}

final class PurposeValueTests: XCTestCase {
    func testRatesByUseAndDate() {
        XCTAssertEqual(DeductibleUse.business.rateMilli(on: day(2026, 3, 1), calendar: cal), 725)
        XCTAssertEqual(DeductibleUse.business.rateMilli(on: day(2026, 7, 1), calendar: cal), 760)
        XCTAssertEqual(DeductibleUse.medical.rateMilli(on: day(2026, 6, 30), calendar: cal), 205)
        XCTAssertEqual(DeductibleUse.medical.rateMilli(on: day(2026, 7, 2), calendar: cal), 235)
        XCTAssertEqual(DeductibleUse.moving.rateMilli(on: day(2025, 5, 1), calendar: cal), 210)
        XCTAssertEqual(DeductibleUse.charity.rateMilli(on: day(2026, 12, 1), calendar: cal), 140)
    }

    func testWhichPurposesEarnARate() {
        XCTAssertEqual(DeductibleUse.of(purposeName: "Customer Visit", isBusiness: true), .business)
        XCTAssertEqual(DeductibleUse.of(purposeName: "Medical", isBusiness: false), .medical)
        XCTAssertEqual(DeductibleUse.of(purposeName: "Charity", isBusiness: false), .charity)
        XCTAssertNil(DeductibleUse.of(purposeName: "Commute", isBusiness: false))
        XCTAssertNil(DeductibleUse.of(purposeName: "Personal", isBusiness: false))
    }

    func testYearAndMonthTotals() {
        let now = day(2026, 12, 18)
        let rows = PurposeValue.build([
            .init(purpose: "Customer Visit", isBusiness: true, date: day(2026, 12, 2), miles: 10),   // 760 → $7.60
            .init(purpose: "Customer Visit", isBusiness: true, date: day(2026, 3, 2), miles: 10),    // 725 → $7.25
            .init(purpose: "Customer Visit", isBusiness: true, date: day(2025, 12, 2), miles: 10),   // last year: left out
            .init(purpose: "Medical", isBusiness: false, date: day(2026, 12, 5), miles: 20),         // 235 → $4.70
            .init(purpose: "Commute", isBusiness: false, date: day(2026, 12, 6), miles: 30),         // no rate
            .init(purpose: "", isBusiness: true, date: day(2026, 1, 6), miles: 1),                   // counts as Business
        ], known: [("Meeting", true)], now: now, calendar: cal)

        let visit = rows.first { $0.name == "Customer Visit" }
        XCTAssertEqual(visit?.yearCents, 1485)
        XCTAssertEqual(visit?.monthCents, 760)
        XCTAssertEqual(visit?.yearMilesTenths, 200)
        XCTAssertEqual(visit?.drives, 2)
        XCTAssertEqual(rows.first { $0.name == "Medical" }?.yearCents, 470)
        XCTAssertEqual(rows.first { $0.name == "Commute" }?.yearCents, 0)
        XCTAssertEqual(rows.first { $0.name == "Commute" }?.monthMilesTenths, 300)
        XCTAssertEqual(rows.first { $0.name == "Business" }?.yearCents, 73) // 10 tenths × 725 / 100 = 72.5 → 73
        XCTAssertEqual(rows.first { $0.name == "Meeting" }?.drives, 0)
        XCTAssertEqual(rows.first?.name, "Customer Visit")
    }
}
