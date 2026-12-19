import XCTest
@testable import GloveboxCore

final class SpokenSummaryTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func at(_ d: Int, _ h: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!
    }

    func testMonthWithBusinessAndWaiting() {
        var s = WidgetSnapshot.empty
        s.months = [MonthTotal(year: 2026, month: 12, miles: 508.04, businessMiles: 322, value: 244.72)]
        s.unsortedCount = 3
        XCTAssertEqual(SpokenSummary.month(s, now: at(18, 12), calendar: cal),
                       "This month you've driven 508 miles, 322 miles of it for business, worth $244.72. 3 drives are waiting to be sorted.")
    }

    func testMonthWithNothing() {
        XCTAssertEqual(SpokenSummary.month(.empty, now: at(18, 12), calendar: cal), "No drives logged yet this month.")
    }

    func testLastDriveUnsorted() {
        var s = WidgetSnapshot.empty
        s.lastDrive = LastDrive(startDate: at(18, 9), endDate: at(18, 10), startName: "Home", endName: "Office",
                                miles: 12.4, classification: "unsorted", value: 0)
        let text = SpokenSummary.lastDrive(s, now: at(18, 12), calendar: cal)
        XCTAssertTrue(text.hasPrefix("Your last drive was 12.4 miles from Home to Office, ending "), text)
        XCTAssertTrue(text.hasSuffix("It isn't sorted yet."), text)
    }

    func testLastDriveBusinessAndNone() {
        var s = WidgetSnapshot.empty
        s.lastDrive = LastDrive(startDate: at(18, 9), endDate: at(18, 10), startName: "", endName: "",
                                miles: 1, classification: "business", value: 0.76)
        let text = SpokenSummary.lastDrive(s, now: at(18, 12), calendar: cal)
        XCTAssertTrue(text.hasPrefix("Your last drive was 1 mile, ending "), text)
        XCTAssertTrue(text.hasSuffix("It's sorted as business, worth $0.76."), text)
        XCTAssertEqual(SpokenSummary.lastDrive(.empty, now: at(18, 12), calendar: cal), "Glovebox hasn't logged a drive yet.")
    }
}
