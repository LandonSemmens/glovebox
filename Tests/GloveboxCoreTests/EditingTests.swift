import XCTest
@testable import GloveboxCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let home = (lat: 40.0, lon: -111.0)

/// A point `north` meters north of home at `sec` seconds after t0.
private func pt(_ north: Double, _ sec: Double, east: Double = 0) -> GeoPoint {
    let p = Geo.offset(lat: home.lat, lon: home.lon, north: north, east: east)
    return GeoPoint(lat: p.lat, lon: p.lon, time: t0.addingTimeInterval(sec))
}

/// 0 -> 2000 m north at 20 m/s (one point per 200 m), a 5-minute stop at 2000 m (one point
/// on arrival, one 10 m on when it leaves), then on to 4000 m.
private func twoLegRoute() -> [GeoPoint] {
    var p: [GeoPoint] = []
    for i in 0...10 { p.append(pt(Double(i) * 200, Double(i) * 10)) }        // 0..2000 m, t 0..100
    p.append(pt(2010, 400))                                                   // leaves after 300 s
    for i in 1...10 { p.append(pt(2010 + Double(i) * 199, 400 + Double(i) * 10)) } // to 3,000-ish
    return p
}

final class TrackTests: XCTestCase {
    func testStoredTimesAreUsedAndKeptInOrder() {
        let c = [40.0, -111.0, 40.001, -111.0, 40.002, -111.0]
        let times = [t0.timeIntervalSince1970, t0.timeIntervalSince1970 + 50, t0.timeIntervalSince1970 + 40]
        let p = Track.points(coordinates: c, times: times, start: t0, end: t0.addingTimeInterval(100))
        XCTAssertEqual(p.map { $0.time.timeIntervalSince(t0) }, [0, 50, 50], "never goes backwards")
    }

    func testOldRoutesGetTimesByDistance() {
        let c = Geo.flatten([pt(0, 0), pt(100, 0), pt(400, 0)])
        let p = Track.points(coordinates: c, times: [], start: t0, end: t0.addingTimeInterval(400))
        XCTAssertEqual(p[1].time.timeIntervalSince(t0), 100, accuracy: 0.5)
        XCTAssertEqual(p[2].time.timeIntervalSince(t0), 400, accuracy: 0.001)
    }

    func testTimesClampedToTheDrive() {
        let c = Geo.flatten([pt(0, 0), pt(100, 0)])
        let times = [t0.timeIntervalSince1970 - 500, t0.timeIntervalSince1970 + 9999]
        let p = Track.points(coordinates: c, times: times, start: t0, end: t0.addingTimeInterval(60))
        XCTAssertEqual(p[0].time, t0)
        XCTAssertEqual(p[1].time, t0.addingTimeInterval(60))
    }
}

final class StopTests: XCTestCase {
    func testFindsTheFiveMinuteStop() {
        let s = StopFinder.stops(twoLegRoute())
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].arriveIndex, 10)
        XCTAssertEqual(s[0].leaveIndex, 11)
        XCTAssertEqual(s[0].duration, 300, accuracy: 0.001)
    }

    func testShortPauseIsNotAStop() {
        var r = twoLegRoute()
        r[11].time = r[10].time.addingTimeInterval(40)
        for i in 12..<r.count { r[i].time = r[11].time.addingTimeInterval(Double(i - 11) * 10) }
        XCTAssertTrue(StopFinder.stops(r).isEmpty)
    }

    func testPauseAtTheVeryStartOrEndIsLeftOut() {
        // Sat at the start for 5 minutes, then drove off: that's the drive's start, not a stop.
        let r = [pt(0, 0), pt(10, 300), pt(500, 330), pt(1000, 360), pt(1500, 390)]
        XCTAssertTrue(StopFinder.stops(r).isEmpty)
    }

    func testJitterWhileParkedIsOneStop() {
        var r: [GeoPoint] = []
        for i in 0...5 { r.append(pt(Double(i) * 300, Double(i) * 15)) }      // to 1500 m by 75 s
        for k in 1...6 { r.append(pt(1500 + Double(k % 2) * 12, 75 + Double(k) * 40, east: Double(k) * 5)) } // jitter 4 min
        for i in 1...5 { r.append(pt(1500 + Double(i) * 300, 315 + Double(i) * 15)) }
        let s = StopFinder.stops(r)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].arriveIndex, 5)
        XCTAssertEqual(s[0].leaveIndex, 11)
    }
}

final class SplitTests: XCTestCase {
    func testSplitAtTheStop() {
        let r = twoLegRoute()
        let total = 4.0
        let s = DriveSplit.split(r, miles: total, endFirst: 10, startSecond: 11)!
        XCTAssertEqual(s.first.count, 11)
        XCTAssertEqual(s.second.count, 11)
        XCTAssertEqual(s.firstEnd, t0.addingTimeInterval(100))
        XCTAssertEqual(s.secondStart, t0.addingTimeInterval(400))
        XCTAssertEqual(s.firstMiles + s.secondMiles, total, accuracy: 1e-9, "no miles lost or made up")
        // 2000 m against 1990 m of route.
        XCTAssertEqual(s.firstMiles / s.secondMiles, 2000 / 1990, accuracy: 0.01)
    }

    func testSplitAtOnePointSharesIt() {
        let r = twoLegRoute()
        let s = DriveSplit.split(r, miles: 3, endFirst: 5, startSecond: 5)!
        XCTAssertEqual(s.first.last, s.second.first)
        XCTAssertEqual(s.firstEnd, s.secondStart)
    }

    func testCannotSplitOffAnEmptyHalf() {
        let r = twoLegRoute()
        XCTAssertNil(DriveSplit.split(r, miles: 3, endFirst: 0, startSecond: 0))
        XCTAssertNil(DriveSplit.split(r, miles: 3, endFirst: r.count - 1, startSecond: r.count - 1))
        XCTAssertNil(DriveSplit.split(r, miles: 3, endFirst: 6, startSecond: 5))
        XCTAssertNil(DriveSplit.split([pt(0, 0), pt(100, 10)], miles: 1, endFirst: 1, startSecond: 1))
    }

    func testSplitOfARouteThatNeverMovedGoesByTime() {
        let r = [pt(0, 0), pt(0, 100), pt(0, 400)]
        let s = DriveSplit.split(r, miles: 1, endFirst: 1, startSecond: 1)!
        XCTAssertEqual(s.firstMiles, 0.25, accuracy: 1e-9)
    }

    func testNearestSplitIndexAvoidsTheEnds() {
        let r = twoLegRoute()
        let near = Geo.offset(lat: home.lat, lon: home.lon, north: 990, east: 30)
        XCTAssertEqual(DriveSplit.nearestSplitIndex(r, lat: near.lat, lon: near.lon), 5)
        XCTAssertEqual(DriveSplit.nearestSplitIndex(r, lat: home.lat, lon: home.lon), 1)
    }
}

final class JoinTests: XCTestCase {
    func testJoinInTimeOrder() {
        let a = JoinPart(start: t0, end: t0.addingTimeInterval(600), miles: 3, points: [pt(0, 0), pt(100, 600)])
        let b = JoinPart(start: t0.addingTimeInterval(900), end: t0.addingTimeInterval(1500), miles: 2.5,
                         points: [pt(110, 900), pt(300, 1500)])
        let c = JoinPart(start: t0.addingTimeInterval(1600), end: t0.addingTimeInterval(1700), miles: 0.5, points: [])
        let j = DriveJoin.join([c, b, a])!
        XCTAssertEqual(j.start, t0)
        XCTAssertEqual(j.end, t0.addingTimeInterval(1700))
        XCTAssertEqual(j.miles, 6, accuracy: 1e-9)
        XCTAssertEqual(j.points, [pt(0, 0), pt(100, 600), pt(110, 900), pt(300, 1500)])
        XCTAssertNil(DriveJoin.join([a]))
    }

    func testConsecutive() {
        XCTAssertTrue(DriveJoin.areConsecutive([3, 4]))
        XCTAssertTrue(DriveJoin.areConsecutive([5, 3, 4]))
        XCTAssertFalse(DriveJoin.areConsecutive([3, 5]), "a drive in between")
        XCTAssertFalse(DriveJoin.areConsecutive([3]))
        XCTAssertFalse(DriveJoin.areConsecutive([3, 3]))
    }
}

final class RoundTripTests: XCTestCase {
    func testDoublesAndHalves() {
        XCTAssertEqual(RoundTrip.miles(6.2, was: false, now: true), 12.4, accuracy: 1e-9)
        XCTAssertEqual(RoundTrip.miles(12.4, was: true, now: false), 6.2, accuracy: 1e-9)
        XCTAssertEqual(RoundTrip.miles(12.4, was: true, now: true), 12.4)
        XCTAssertEqual(RoundTrip.label("Office"), "Office (round trip)")
    }

    func testReportShowsRoundTripAndCountsDoubledMiles() {
        var d = LogDrive(startDate: t0, endDate: t0.addingTimeInterval(600), startName: "Home", endName: "Office",
                         miles: 12.4, kind: .business)
        d.roundTrip = true
        let r = MileageReport.build(drives: [d], range: ReportRange(start: t0.addingTimeInterval(-1), end: t0.addingTimeInterval(1)),
                                    scope: .business)
        XCTAssertEqual(r.rows[0].to, "Office (round trip)")
        XCTAssertEqual(r.totals.milesTenths, 124)
    }
}

final class EndpointMoveTests: XCTestCase {
    private func straight() -> [GeoPoint] { (0...10).map { pt(Double($0) * 100, Double($0) * 10) } } // 1000 m

    func testDroppingTheEndOnTheRouteShortensIt() {
        let r = straight()
        let spot = Geo.offset(lat: home.lat, lon: home.lon, north: 700, east: 10)
        let m = EndpointEditor.move(r, .end, lat: spot.lat, lon: spot.lon, miles: Geo.miles(fromMeters: 1000))!
        XCTAssertTrue(m.onRoute)
        XCTAssertEqual(m.points.count, 9)
        XCTAssertEqual(m.removedMeters, 300, accuracy: 0.5)
        XCTAssertEqual(Geo.miles(fromMeters: 710) , m.miles, accuracy: 0.001)
        XCTAssertEqual(m.points.last!.time, r.last!.time)
    }

    func testMovingTheEndOffTheRouteAddsARoadLeg() {
        let r = straight()
        let spot = Geo.offset(lat: home.lat, lon: home.lon, north: 1000, east: 500)
        let m = EndpointEditor.move(r, .end, lat: spot.lat, lon: spot.lon, miles: 1)!
        XCTAssertFalse(m.onRoute)
        XCTAssertEqual(m.removedMeters, 0, accuracy: 0.001)
        XCTAssertEqual(m.addedMeters, 600, accuracy: 1)
        XCTAssertEqual(m.miles, 1 + Geo.miles(fromMeters: 600), accuracy: 0.001)
        XCTAssertEqual(m.points.count, 12)
    }

    func testMovingTheStartKeepsTheRest() {
        let r = straight()
        let spot = Geo.offset(lat: home.lat, lon: home.lon, north: 200, east: 0)
        let m = EndpointEditor.move(r, .start, lat: spot.lat, lon: spot.lon, miles: Geo.miles(fromMeters: 1000))!
        XCTAssertEqual(m.points.count, 10)
        XCTAssertEqual(m.points[0].time, r[0].time)
        XCTAssertEqual(m.miles, Geo.miles(fromMeters: 800), accuracy: 0.001)
    }

    func testALoopHomeIsNotCutAtTheStart() {
        // Out 1000 m and back home; moving the end a little must not cut at point 0.
        var r = straight()
        for i in 1...10 { r.append(pt(1000 - Double(i) * 100, 100 + Double(i) * 10, east: 20)) }
        let spot = Geo.offset(lat: home.lat, lon: home.lon, north: 5, east: 25)
        let m = EndpointEditor.move(r, .end, lat: spot.lat, lon: spot.lon, miles: Geo.miles(fromMeters: 2000))!
        XCTAssertEqual(m.points.count, r.count + 1)
        XCTAssertGreaterThan(m.miles, 1.2)
    }

    func testMilesNeverGoNegative() {
        let r = straight()
        let spot = Geo.offset(lat: home.lat, lon: home.lon, north: 500, east: 0)
        XCTAssertEqual(EndpointEditor.move(r, .end, lat: spot.lat, lon: spot.lon, miles: 0.01)!.miles, 0)
    }
}

final class UndoStackTests: XCTestCase {
    func testLastInFirstOutWithLimit() {
        var s = UndoStack<Int>(limit: 3)
        XCTAssertTrue(s.isEmpty)
        for i in 1...5 { s.push("edit \(i)", i) }
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s.topLabel, "edit 5")
        XCTAssertEqual(s.pop()?.entry, 5)
        XCTAssertEqual(s.pop()?.entry, 4)
        XCTAssertEqual(s.pop()?.entry, 3)
        XCTAssertNil(s.pop())
    }

    func testUpdateRewritesEntries() {
        var s = UndoStack<[String]>()
        s.push("a", ["old", "x"])
        s.push("b", ["old"])
        s.update { e in e = e.map { $0 == "old" ? "new" : $0 } }
        XCTAssertEqual(s.pop()?.entry, ["new"])
        XCTAssertEqual(s.pop()?.entry, ["new", "x"])
        s.push("c", [])
        s.clear()
        XCTAssertTrue(s.isEmpty)
    }
}

final class ExpenseTests: XCTestCase {
    func testTotalsByKind() {
        let t = ExpenseTotals.of([ExpenseItem(kind: .parking, amount: 6.5), ExpenseItem(kind: .parking, amount: 2.004),
                                  ExpenseItem(kind: .toll, amount: 1.25), ExpenseItem(kind: .gas, amount: 41.17),
                                  ExpenseItem(kind: .other, amount: -3)])
        XCTAssertEqual(t.parkingCents, 850)
        XCTAssertEqual(t.tollsCents, 125)
        XCTAssertEqual(t.gasCents, 4117)
        XCTAssertEqual(t.otherCents, 0, "negative amounts are ignored")
        XCTAssertEqual(t.totalCents, 5092)
    }

    func testParseAmount() {
        XCTAssertEqual(parseAmount("12.50"), 12.5)
        XCTAssertEqual(parseAmount(" $12,50 "), 12.5)
        XCTAssertNil(parseAmount("abc"))
        XCTAssertNil(parseAmount("-1"))
    }

    func testExpensesFlowIntoReportAndCSV() {
        var d = LogDrive(startDate: t0, endDate: t0.addingTimeInterval(600), startName: "Home", endName: "Office",
                         miles: 10, kind: .business, vehicle: "Truck")
        d.parking = 8.5; d.tolls = 1.25; d.gas = 40; d.otherExpenses = 2
        let r = MileageReport.build(drives: [d, d], range: ReportRange(start: t0.addingTimeInterval(-1), end: t0.addingTimeInterval(1)),
                                    scope: .business)
        XCTAssertEqual(r.totals.parkingCents, 1700)
        XCTAssertEqual(r.totals.gasCents, 8000)
        XCTAssertEqual(r.totals.otherCents, 400)
        XCTAssertEqual(r.totals.expenseCents, 10350)
        let csv = ReportCSV.make(r)
        XCTAssertTrue(csv.contains(",8.50,1.25,40.00,2.00,"), csv)
        XCTAssertTrue(csv.contains(",17.00,2.50,80.00,4.00,"), csv)
    }
}

final class VehicleTotalsTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func testPerVehicleTotalsAndOdometer() {
        func drive(_ v: String, _ miles: Double, _ kind: LogKind, gas: Double = 0) -> LogDrive {
            var d = LogDrive(startDate: day(2026, 3, 4), endDate: day(2026, 3, 4), startName: "A", endName: "B",
                             miles: miles, kind: kind, vehicle: v)
            d.gas = gas
            return d
        }
        let range = ReportRange.year(2026, calendar: cal)
        let odo = [OdometerEntry(vehicle: "Truck", date: day(2025, 1, 2), reading: 40000),
                   OdometerEntry(vehicle: "Truck", date: day(2026, 1, 3), reading: 45210),
                   OdometerEntry(vehicle: "Truck", date: day(2026, 6, 1), reading: 47000),
                   OdometerEntry(vehicle: "Car", date: day(2025, 12, 30), reading: 1200.5)]
        let r = MileageReport.build(drives: [drive("Truck", 10, .business, gas: 30), drive("Truck", 5, .personal),
                                             drive("Car", 3, .business), drive("", 1, .personal)],
                                    range: range, scope: .all, odometers: odo, calendar: cal)
        XCTAssertEqual(r.vehicles.map(\.name), ["Truck", "Car", "No vehicle"])
        let truck = r.vehicles[0]
        XCTAssertEqual(truck.drives, 2)
        XCTAssertEqual(truck.milesTenths, 150)
        XCTAssertEqual(truck.businessMilesTenths, 100)
        XCTAssertEqual(truck.expenseCents, 3000)
        XCTAssertEqual(truck.odometer?.reading, 45210, "earliest reading inside the year")
        XCTAssertEqual(r.vehicles[1].odometer?.reading, 1200.5, "else the latest before it")
        XCTAssertNil(r.vehicles[2].odometer)
        XCTAssertEqual(OdometerEntry.text(45210), "45,210")
        XCTAssertEqual(OdometerEntry.text(1200.5), "1,200.5")
        let csv = ReportCSV.make(r, calendar: cal)
        XCTAssertTrue(csv.contains("Truck,2,15.0,10.0,7.25,30.00,\"45,210\",2026-01-03"), csv)
    }

    func testNoVehicleNamesNoBlock() {
        let d = LogDrive(startDate: day(2026, 3, 4), endDate: day(2026, 3, 4), startName: "A", endName: "B", miles: 1, kind: .business)
        let r = MileageReport.build(drives: [d], range: .year(2026, calendar: cal), scope: .all, calendar: cal)
        XCTAssertTrue(r.vehicles.isEmpty)
        XCTAssertFalse(ReportCSV.make(r, calendar: cal).contains("By vehicle"))
    }
}
