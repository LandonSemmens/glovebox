import XCTest
@testable import GloveboxCore

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    c.firstWeekday = 1
    c.locale = Locale(identifier: "en_US_POSIX")
    return c
}()

private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

private func drive(_ when: Date, miles: Double, _ kind: LogKind, from: String = "Home", to: String = "Office",
                   purpose: String = "", vehicle: String = "") -> LogDrive {
    LogDrive(startDate: when, endDate: when.addingTimeInterval(1200), startName: from, endName: to,
             miles: miles, kind: kind, purpose: purpose, vehicle: vehicle)
}

final class RateTests: XCTestCase {
    func testRatesChangeOnTheRightDay() {
        XCTAssertEqual(MileageRates.rateMilli(on: date(2026, 1, 1, 0), calendar: cal), 725)
        XCTAssertEqual(MileageRates.rateMilli(on: date(2026, 6, 30, 23, 59), calendar: cal), 725)
        XCTAssertEqual(MileageRates.rateMilli(on: date(2026, 7, 1, 0), calendar: cal), 760)
        XCTAssertEqual(MileageRates.rateMilli(on: date(2026, 12, 31), calendar: cal), 760)
        XCTAssertEqual(MileageRates.rateMilli(on: date(2025, 8, 1), calendar: cal), 700)
        XCTAssertEqual(MileageRates.rateMilli(on: date(2024, 3, 1), calendar: cal), 670)
        XCTAssertEqual(MileageRates.rateMilli(on: date(2023, 12, 31), calendar: cal), 655)
        XCTAssertEqual(MileageRates.rateMilli(on: date(2022, 9, 1), calendar: cal), 625)
        XCTAssertEqual(MileageRates.rateMilli(on: date(2019, 1, 1), calendar: cal), 585)
        XCTAssertEqual(MileageRates.rate(on: date(2026, 7, 2), calendar: cal), 0.76, accuracy: 1e-9)
    }
}

final class RangeTests: XCTestCase {
    func testMonthKeyMath() {
        let k = MonthKey(year: 2026, month: 12)
        XCTAssertEqual(k.adding(1), MonthKey(year: 2027, month: 1))
        XCTAssertEqual(k.adding(-12), MonthKey(year: 2025, month: 12))
        XCTAssertEqual(MonthKey(index: k.index), k)
        XCTAssertEqual(MonthKey(year: 2026, month: 3).code, "2026-03")
        XCTAssertEqual(k.name, "December 2026")
        XCTAssertTrue(MonthKey(year: 2026, month: 11) < k)
        XCTAssertEqual(MonthKey(containing: date(2026, 12, 31, 23, 59), calendar: cal), k)
    }

    func testMonthRangeBounds() {
        let r = ReportRange.month(MonthKey(year: 2026, month: 12), calendar: cal)
        XCTAssertEqual(r.start, date(2026, 12, 1, 0))
        XCTAssertEqual(r.end, date(2027, 1, 1, 0))
        XCTAssertTrue(r.contains(date(2026, 12, 1, 0)))
        XCTAssertTrue(r.contains(date(2026, 12, 31, 23, 59)))
        XCTAssertFalse(r.contains(date(2027, 1, 1, 0)))
        XCTAssertFalse(r.contains(date(2026, 11, 30, 23, 59)))
        XCTAssertEqual(r.label(calendar: cal), "December 2026")
        XCTAssertEqual(r.months(calendar: cal), [MonthKey(year: 2026, month: 12)])
    }

    func testYearAndCustom() {
        let y = ReportRange.year(2026, calendar: cal)
        XCTAssertEqual(y.label(calendar: cal), "2026")
        XCTAssertEqual(y.months(calendar: cal).count, 12)
        // Custom includes both end days; swapped dates are fixed.
        let c = ReportRange.custom(from: date(2026, 12, 15, 18), to: date(2026, 12, 1, 8), calendar: cal)
        XCTAssertEqual(c.start, date(2026, 12, 1, 0))
        XCTAssertEqual(c.end, date(2026, 12, 16, 0))
        XCTAssertTrue(c.contains(date(2026, 12, 15, 23, 30)))
        XCTAssertEqual(c.label(calendar: cal), "Dec 1, 2026 to Dec 15, 2026")
        let across = ReportRange.custom(from: date(2026, 11, 20), to: date(2027, 1, 3), calendar: cal)
        XCTAssertEqual(across.months(calendar: cal).map(\.code), ["2026-11", "2026-12", "2027-01"])
    }

    func testPresets() {
        let now = date(2026, 12, 16)
        let a = date(2026, 3, 1), b = date(2026, 3, 9)
        XCTAssertEqual(ReportPreset.thisMonth.range(now: now, customFrom: a, customTo: b, calendar: cal),
                       .month(MonthKey(year: 2026, month: 12), calendar: cal))
        XCTAssertEqual(ReportPreset.lastMonth.range(now: now, customFrom: a, customTo: b, calendar: cal),
                       .month(MonthKey(year: 2026, month: 11), calendar: cal))
        XCTAssertEqual(ReportPreset.lastYear.range(now: now, customFrom: a, customTo: b, calendar: cal),
                       .year(2025, calendar: cal))
        // January: "last month" is December of the year before.
        XCTAssertEqual(ReportPreset.lastMonth.range(now: date(2027, 1, 3), customFrom: a, customTo: b, calendar: cal),
                       .month(MonthKey(year: 2026, month: 12), calendar: cal))
        XCTAssertEqual(ReportPreset.custom.range(now: now, customFrom: a, customTo: b, calendar: cal).end, date(2026, 3, 10, 0))
    }
}

final class ReportBuildTests: XCTestCase {
    let dec = ReportRange.month(MonthKey(year: 2026, month: 12), calendar: cal)

    var fixture: [LogDrive] {
        [
            drive(date(2026, 12, 9, 15), miles: 12.3, .business, from: "Office", to: "Smith & Co", purpose: "Customer Visit"),
            drive(date(2026, 12, 3, 9, 30), miles: 10.04, .business, purpose: "Business"),
            drive(date(2026, 12, 5, 10), miles: 5, .personal),
            drive(date(2026, 12, 6, 10), miles: 3, .unsorted),
            drive(date(2026, 11, 30, 23), miles: 40, .business),
            drive(date(2027, 1, 1, 0, 1), miles: 40, .business),
        ]
    }

    func testBusinessReport() {
        let r = MileageReport.build(drives: fixture, range: dec, scope: .business, generatedAt: date(2027, 1, 1), calendar: cal)
        XCTAssertEqual(r.rows.count, 2)
        // Sorted oldest first.
        XCTAssertEqual(r.rows[0].date, date(2026, 12, 3, 9, 30))
        // 10.04 mi rounds to 10.0 mi; 10.0 x $0.76 = $7.60.
        XCTAssertEqual(r.rows[0].milesTenths, 100)
        XCTAssertEqual(r.rows[0].rateMilli, 760)
        XCTAssertEqual(r.rows[0].valueCents, 760)
        // 12.3 x 0.76 = 9.348 -> $9.35.
        XCTAssertEqual(r.rows[1].valueCents, 935)
        XCTAssertEqual(r.totals.drives, 2)
        XCTAssertEqual(r.totals.milesTenths, 223)
        XCTAssertEqual(r.totals.businessMilesTenths, 223)
        XCTAssertEqual(r.totals.valueCents, 1695)
        XCTAssertEqual(r.leftOutUnsorted, 1)
        XCTAssertEqual(r.months, [MonthSubtotal(month: MonthKey(year: 2026, month: 12), drives: 2, milesTenths: 223, valueCents: 1695)])
    }

    func testAllDrivesReport() {
        let r = MileageReport.build(drives: fixture, range: dec, scope: .all, calendar: cal)
        XCTAssertEqual(r.rows.count, 4)
        XCTAssertEqual(r.totals.milesTenths, 223 + 50 + 30)
        XCTAssertEqual(r.totals.personalMilesTenths, 50)
        XCTAssertEqual(r.totals.unsortedMilesTenths, 30)
        XCTAssertEqual(r.totals.valueCents, 1695, "only business drives earn value")
        XCTAssertEqual(r.leftOutUnsorted, 0)
        let personal = r.rows.first { $0.kind == .personal }
        XCTAssertEqual(personal?.rateMilli, 0)
        XCTAssertEqual(personal?.valueCents, 0)
    }

    func testRateFollowsTheDriveDateAcrossJuly() {
        let drives = [drive(date(2026, 6, 30, 22), miles: 10, .business), drive(date(2026, 7, 1, 8), miles: 10, .business)]
        let r = MileageReport.build(drives: drives, range: .year(2026, calendar: cal), scope: .business, calendar: cal)
        XCTAssertEqual(r.rows.map(\.valueCents), [725, 760])
        XCTAssertEqual(r.rows.map(\.rateMilli), [725, 760])
        XCTAssertEqual(r.months.map(\.month.month), [6, 7])
        XCTAssertEqual(r.totals.valueCents, 1485)
    }

    func testEmptyRange() {
        let r = MileageReport.build(drives: [], range: dec, scope: .business, calendar: cal)
        XCTAssertTrue(r.rows.isEmpty)
        XCTAssertEqual(r.totals, ReportTotals())
        XCTAssertTrue(r.months.isEmpty)
    }

    func testExpensesAreCarried() {
        var d = drive(date(2026, 12, 2), miles: 4, .business)
        d.parking = 6.5
        d.tolls = 1.25
        let r = MileageReport.build(drives: [d], range: dec, scope: .business, calendar: cal)
        XCTAssertEqual(r.totals.parkingCents, 650)
        XCTAssertEqual(r.totals.tollsCents, 125)
    }
}

final class ReportFormatTests: XCTestCase {
    func testNumbers() {
        XCTAssertEqual(ReportFormat.grouped(0), "0")
        XCTAssertEqual(ReportFormat.grouped(999), "999")
        XCTAssertEqual(ReportFormat.grouped(1234567), "1,234,567")
        XCTAssertEqual(ReportFormat.money(cents: 123456), "$1,234.56")
        XCTAssertEqual(ReportFormat.money(cents: 5), "$0.05")
        XCTAssertEqual(ReportFormat.miles(tenths: 12345), "1,234.5")
        XCTAssertEqual(ReportFormat.miles(tenths: 7), "0.7")
        XCTAssertEqual(ReportFormat.rate(milli: 725), "$0.725")
        XCTAssertEqual(ReportFormat.rate(milli: 700), "$0.700")
    }

    func testDatesAndTimes() {
        XCTAssertEqual(ReportFormat.usDate(date(2026, 12, 3), calendar: cal), "12/03/2026")
        XCTAssertEqual(ReportFormat.isoDate(date(2026, 2, 9), calendar: cal), "2026-02-09")
        XCTAssertEqual(ReportFormat.longDate(date(2026, 12, 3), calendar: cal), "Dec 3, 2026")
        XCTAssertEqual(ReportFormat.time(date(2026, 12, 3, 15, 5), calendar: cal), "3:05 PM")
        XCTAssertEqual(ReportFormat.time(date(2026, 12, 3, 0, 7), calendar: cal), "12:07 AM")
        XCTAssertEqual(ReportFormat.time(date(2026, 12, 3, 12, 0), calendar: cal), "12:00 PM")
    }
}

final class CSVTests: XCTestCase {
    func testEscape() {
        XCTAssertEqual(CSV.escape("plain"), "plain")
        XCTAssertEqual(CSV.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(CSV.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSV.escape("two\nlines"), "\"two\nlines\"")
        XCTAssertEqual(CSV.escape(""), "")
    }

    func testFormulaGuard() {
        XCTAssertEqual(CSV.text("=SUM(A1)"), "'=SUM(A1)")
        XCTAssertEqual(CSV.text("@home"), "'@home")
        XCTAssertEqual(CSV.text("+1 555"), "'+1 555")
        XCTAssertEqual(CSV.text("Home"), "Home")
        XCTAssertEqual(CSV.text("=a,b"), "\"'=a,b\"")
    }

    func testWholeFile() {
        let drives = [drive(date(2026, 12, 3, 9, 30), miles: 10.04, .business, from: "Home", to: "Smith, Co",
                            purpose: "Customer Visit", vehicle: "My car")]
        let r = MileageReport.build(drives: drives, range: .month(MonthKey(year: 2026, month: 12), calendar: cal),
                                    scope: .business, calendar: cal)
        let lines = ReportCSV.make(r, calendar: cal).components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "Date,Start time,From,To,Type,Purpose,Client,Vehicle,Miles,Rate ($/mi),Value ($),Parking ($),Tolls ($),Gas ($),Other ($),Notes")
        XCTAssertEqual(lines[1], "2026-12-03,9:30 AM,Home,\"Smith, Co\",Business,Customer Visit,,My car,10.0,0.760,7.60,,,,,")
        XCTAssertEqual(lines[2], "Total,,,,,1 drive,,,10.0,,7.60,,,,,")
        XCTAssertEqual(lines[3], "")
        XCTAssertEqual(lines[4], "By vehicle,Drives,Miles,Business miles,Value ($),Expenses ($),Odometer,Odometer date")
        XCTAssertEqual(lines[5], "My car,1,10.0,10.0,7.60,0.00,,")
        XCTAssertEqual(lines[6], "", "file ends with a line break")
        XCTAssertEqual(lines.count, 7)
        let data = ReportCSV.data(r, calendar: cal)
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
    }

    func testPersonalRowHasNoRateOrValue() {
        let r = MileageReport.build(drives: [drive(date(2026, 12, 3), miles: 5, .personal)],
                                    range: .month(MonthKey(year: 2026, month: 12), calendar: cal), scope: .all, calendar: cal)
        let row = ReportCSV.make(r, calendar: cal).components(separatedBy: "\r\n")[1]
        XCTAssertTrue(row.contains(",Personal,"))
        XCTAssertTrue(row.hasSuffix(",5.0,,,,,,,"), row)
    }
}

final class ReportNamingTests: XCTestCase {
    func testNames() {
        let dec = ReportRange.month(MonthKey(year: 2026, month: 12), calendar: cal)
        XCTAssertEqual(ReportNaming.baseName(for: dec, calendar: cal), "Glovebox mileage 2026-12")
        XCTAssertEqual(ReportNaming.baseName(for: dec, scope: .all, calendar: cal), "Glovebox mileage 2026-12 (all drives)")
        XCTAssertEqual(ReportNaming.baseName(for: .year(2026, calendar: cal), calendar: cal), "Glovebox mileage 2026")
        let c = ReportRange.custom(from: date(2026, 12, 1), to: date(2026, 12, 15), calendar: cal)
        XCTAssertEqual(ReportNaming.baseName(for: c, calendar: cal), "Glovebox mileage 2026-12-01 to 2026-12-15")
    }
}

final class ScheduleTests: XCTestCase {
    func testNothingDueWhenCaughtUp() {
        XCTAssertEqual(ReportSchedule.dueMonths(now: date(2026, 12, 16), lastSaved: MonthKey(year: 2026, month: 11), calendar: cal), [])
        XCTAssertEqual(ReportSchedule.dueMonths(now: date(2026, 12, 16), lastSaved: MonthKey(year: 2027, month: 3), calendar: cal), [])
    }

    func testLastMonthIsDueOnce() {
        let due = ReportSchedule.dueMonths(now: date(2026, 12, 1, 0, 5), lastSaved: MonthKey(year: 2026, month: 10), calendar: cal)
        XCTAssertEqual(due, [MonthKey(year: 2026, month: 11)])
        XCTAssertEqual(ReportSchedule.dueMonths(now: date(2026, 12, 16), lastSaved: nil, calendar: cal), [MonthKey(year: 2026, month: 11)])
    }

    func testMonthInProgressIsNeverDue() {
        // On Nov 30 the newest finished month is October.
        XCTAssertEqual(ReportSchedule.dueMonths(now: date(2026, 11, 30, 23), lastSaved: nil, calendar: cal), [MonthKey(year: 2026, month: 10)])
    }

    func testYearWrapAndCatchUpLimit() {
        XCTAssertEqual(ReportSchedule.dueMonths(now: date(2027, 1, 5), lastSaved: MonthKey(year: 2026, month: 10), calendar: cal).map(\.code),
                       ["2026-11", "2026-12"])
        XCTAssertEqual(ReportSchedule.dueMonths(now: date(2027, 1, 5), lastSaved: nil, calendar: cal).map(\.code), ["2026-12"])
        XCTAssertEqual(ReportSchedule.dueMonths(now: date(2026, 12, 16), lastSaved: MonthKey(year: 2026, month: 2), calendar: cal).map(\.code),
                       ["2026-09", "2026-10", "2026-11"])
    }

    func testNextRunIsFirstOfNextMonth() {
        XCTAssertEqual(ReportSchedule.nextRunDate(after: date(2026, 12, 16), calendar: cal), date(2027, 1, 1, 1))
        XCTAssertEqual(ReportSchedule.nextRunDate(after: date(2027, 1, 1, 0, 30), calendar: cal), date(2027, 2, 1, 1))
    }
}

final class SummaryTests: XCTestCase {
    let now = date(2026, 12, 16)

    func testMonthBuckets() {
        let drives = [
            drive(date(2026, 12, 3), miles: 10, .business),
            drive(date(2026, 12, 4), miles: 5, .personal),
            drive(date(2026, 12, 5), miles: 2, .unsorted),
            drive(date(2026, 10, 20), miles: 7, .business),
            drive(date(2025, 1, 20), miles: 99, .business),
        ]
        let b = Summary.buckets(drives, by: .month, count: 12, now: now, calendar: cal)
        XCTAssertEqual(b.count, 12)
        XCTAssertEqual(b.first?.start, date(2026, 1, 1, 0))
        XCTAssertEqual(b.last?.start, date(2026, 12, 1, 0))
        XCTAssertEqual(b.last?.businessMiles ?? 0, 10, accuracy: 1e-9)
        XCTAssertEqual(b.last?.personalMiles ?? 0, 5, accuracy: 1e-9)
        XCTAssertEqual(b.last?.unsortedMiles ?? 0, 2, accuracy: 1e-9)
        XCTAssertEqual(b.last?.value ?? 0, 7.6, accuracy: 1e-9)
        XCTAssertEqual(b[9].businessMiles, 7, accuracy: 1e-9, "October")
        XCTAssertEqual(b[10].miles, 0, "empty months stay in the list")
        let t = Summary.total(b)
        XCTAssertEqual(t.miles, 24, accuracy: 1e-9, "the 2025 drive is outside the window")
        XCTAssertEqual(t.value, 7.6 + 7 * 0.76, accuracy: 1e-9)
    }

    func testWeekBuckets() {
        // Dec 16, 2026 is a Wednesday; this calendar's week starts Sunday, Dec 13.
        let drives = [
            drive(date(2026, 12, 14), miles: 4, .business),
            drive(date(2026, 12, 6, 23), miles: 6, .personal),
            drive(date(2026, 12, 13, 0, 0), miles: 1, .business),
        ]
        let b = Summary.buckets(drives, by: .week, count: 12, now: now, calendar: cal)
        XCTAssertEqual(b.count, 12)
        XCTAssertEqual(b.last?.start, date(2026, 12, 13, 0))
        XCTAssertEqual(b.last?.businessMiles ?? 0, 5, accuracy: 1e-9)
        XCTAssertEqual(b[10].personalMiles, 6, accuracy: 1e-9)
        XCTAssertEqual(Summary.buckets([], by: .week, count: 0, now: now, calendar: cal), [])
    }

    func testMilesByPurpose() {
        let drives = [
            drive(date(2026, 12, 1), miles: 5, .business, purpose: "Customer Visit"),
            drive(date(2026, 12, 2), miles: 6, .business, purpose: "Customer Visit"),
            drive(date(2026, 12, 3), miles: 8, .personal),
            drive(date(2026, 12, 4), miles: 3, .business, purpose: "Meeting"),
            drive(date(2026, 11, 4), miles: 50, .business, purpose: "Meeting"),
        ]
        let p = Summary.milesByPurpose(drives, in: .month(MonthKey(year: 2026, month: 12), calendar: cal))
        XCTAssertEqual(p.map(\.name), ["Customer Visit", "Personal", "Meeting"])
        XCTAssertEqual(p.map(\.miles), [11, 8, 3])
    }
}
