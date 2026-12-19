import XCTest
@testable import GloveboxCore

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

private func drive(_ start: Date, _ miles: Double, _ kind: String, value: Double = 0, route: [Double] = []) -> SnapshotDrive {
    SnapshotDrive(startDate: start, endDate: start.addingTimeInterval(1200), startName: "A", endName: "B",
                  miles: miles, classification: kind, value: value, route: route)
}

private extension SnapshotDrive {
    func with(end: Date) -> SnapshotDrive {
        var d = self
        d.endDate = end
        return d
    }
}

final class WidgetExtrasTests: XCTestCase {
    func testWeekDaysOldestFirstWithKinds() {
        let now = at(2026, 12, 18, 15)
        let s = WidgetSnapshot.build(from: [
            drive(at(2026, 12, 18, 9), 10, "business", value: 7.6),
            drive(at(2026, 12, 18, 11), 4, "personal"),
            drive(at(2026, 12, 15), 3, "unsorted"),
            drive(at(2026, 12, 1), 50, "business", value: 38),   // older than a week: not in days
        ], now: now, calendar: cal)
        let days = s.days ?? []
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first?.day, at(2026, 12, 12, 0))
        XCTAssertEqual(days.last?.business, 10)
        XCTAssertEqual(days.last?.personal, 4)
        XCTAssertEqual(days.last?.value, 7.6)
        XCTAssertEqual(days[3].unsorted, 3)
        XCTAssertEqual(days.map(\.miles).reduce(0, +), 17)
    }

    func testUnsortedValueUsesTheRateOfEachDrive() {
        let s = WidgetSnapshot.build(from: [
            drive(at(2026, 12, 2), 10, "unsorted"),  // 0.76
            drive(at(2026, 3, 2), 10, "unsorted"),   // 0.725
        ], now: at(2026, 12, 18), calendar: cal)
        XCTAssertEqual(s.unsortedValue ?? 0, 14.85, accuracy: 0.0001)
    }

    func testNextToSortIsTheNewestFinishedUnsortedDrive() {
        let now = at(2026, 12, 18, 15)
        let s = WidgetSnapshot.build(from: [
            drive(at(2026, 12, 18, 9), 10, "unsorted"),
            drive(at(2026, 12, 18, 11), 4, "unsorted"),
            drive(at(2026, 12, 18, 13), 6, "business", value: 4.56),
            drive(at(2026, 12, 18, 14), 2, "unsorted").with(end: at(2026, 12, 18, 16)),   // still going
        ], now: now, calendar: cal)
        XCTAssertEqual(s.nextToSort?.startDate, at(2026, 12, 18, 11))
        XCTAssertEqual(s.nextToSort?.miles, 4)
        XCTAssertEqual(s.nextToSort?.value ?? 0, 4 * 0.76, accuracy: 0.0001)

        let none = WidgetSnapshot.build(from: [drive(at(2026, 12, 18, 9), 10, "personal")], now: now, calendar: cal)
        XCTAssertNil(none.nextToSort)
    }

    func testLastRouteIsThinnedAndKeepsEnds() {
        var flat: [Double] = []
        for i in 0..<500 { flat += [30 + Double(i) * 0.001, -88 - Double(i) * 0.001] }
        let s = WidgetSnapshot.build(from: [drive(at(2026, 12, 17), 9, "business", route: flat)],
                                     now: at(2026, 12, 18), calendar: cal)
        let r = s.lastRoute ?? []
        XCTAssertEqual(r.count, WidgetSnapshot.routePointsKept * 2)
        XCTAssertEqual(r.first, flat.first)
        XCTAssertEqual(r.last, flat.last)
    }

    func testOldSnapshotWithoutNewFieldsStillDecodes() throws {
        let old = """
        {"generatedAt":0,"months":[{"year":2026,"month":12,"miles":5,"businessMiles":5,"value":3.8}],
         "unsortedCount":2,"unsortedMiles":7}
        """
        let s = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(old.utf8))
        XCTAssertEqual(s.unsortedCount, 2)
        XCTAssertNil(s.days)
        XCTAssertNil(s.lastRoute)
    }

    func testYearToDateAddsThisYearsMonths() {
        let s = WidgetSnapshot.build(from: [
            drive(at(2026, 2, 2), 10, "business", value: 7.25),
            drive(at(2026, 11, 2), 20, "business", value: 15.2),
            drive(at(2025, 12, 2), 30, "business", value: 21),
        ], now: at(2026, 12, 18), calendar: cal)
        let y = s.year(containing: at(2026, 12, 18), calendar: cal)
        XCTAssertEqual(y.businessMiles, 30)
        XCTAssertEqual(y.value, 22.45, accuracy: 0.0001)
    }
}
