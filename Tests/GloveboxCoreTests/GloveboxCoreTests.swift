import XCTest
@testable import GloveboxCore

final class GeoTests: XCTestCase {
    func testOneDegreeOfLatitude() {
        XCTAssertEqual(Geo.distance(30, -88, 31, -88), 111_195, accuracy: 20)
    }

    func testKnownCityPair() {
        // Mobile, AL to Montgomery, AL: about 249 km in a straight line.
        XCTAssertEqual(Geo.distance(30.6954, -88.0399, 32.3792, -86.3077) / 1000, 245, accuracy: 15)
    }

    func testPathLengthAndOffset() {
        let t = Date()
        let a = GeoPoint(lat: 30.69, lon: -88.04, time: t)
        let o = Geo.offset(lat: a.lat, lon: a.lon, north: 300, east: 400)
        let b = GeoPoint(lat: o.lat, lon: o.lon, time: t)
        XCTAssertEqual(Geo.distance(a, b), 500, accuracy: 1)
        XCTAssertEqual(Geo.pathLength([a, b, a]), 1000, accuracy: 2)
        XCTAssertEqual(Geo.pathLength([a]), 0)
        XCTAssertEqual(Geo.miles(fromMeters: 1609.344), 1, accuracy: 1e-9)
    }

    func testSimplifyStraightLineKeepsEnds() {
        let t = Date()
        let pts = (0..<100).map { i -> GeoPoint in
            let o = Geo.offset(lat: 30.69, lon: -88.04, north: Double(i) * 10, east: 0)
            return GeoPoint(lat: o.lat, lon: o.lon, time: t.addingTimeInterval(Double(i)))
        }
        let s = Geo.simplify(pts, tolerance: 5)
        XCTAssertEqual(s.count, 2)
        XCTAssertEqual(s.first, pts.first)
        XCTAssertEqual(s.last, pts.last)
    }

    func testSimplifyKeepsCorner() {
        let t = Date()
        var pts: [GeoPoint] = []
        for i in 0...10 {
            let o = Geo.offset(lat: 30.69, lon: -88.04, north: Double(i) * 50, east: 0)
            pts.append(GeoPoint(lat: o.lat, lon: o.lon, time: t))
        }
        for i in 1...10 {
            let o = Geo.offset(lat: 30.69, lon: -88.04, north: 500, east: Double(i) * 50)
            pts.append(GeoPoint(lat: o.lat, lon: o.lon, time: t))
        }
        XCTAssertEqual(Geo.simplify(pts, tolerance: 5).count, 3)
        XCTAssertEqual(Geo.flatten(Array(pts.prefix(2))).count, 4)
    }
}

final class TripMachineTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let home = (lat: 30.69, lon: -88.04)

    func fix(north: Double, at s: Double, speed: Double, acc: Double = 5) -> GeoPoint {
        let o = Geo.offset(lat: home.lat, lon: home.lon, north: north, east: 0)
        return GeoPoint(lat: o.lat, lon: o.lon, time: t0.addingTimeInterval(s), accuracy: acc, speed: speed)
    }

    func parkedMachine() -> TripMachine {
        var m = TripMachine()
        m.state.parking = GeoPoint(lat: home.lat, lon: home.lon, time: t0.addingTimeInterval(-3600))
        m.state.idleSince = t0.addingTimeInterval(-3600)
        return m
    }

    func finishes(_ actions: [TripAction]) -> [FinishedTrip] {
        actions.compactMap { if case .finish(let f) = $0 { return f } else { return nil } }
    }

    func testFullDriveWithBackfillAndStop() {
        var m = parkedMachine()
        var all: [TripAction] = []
        all += m.handle(.wake(t0, "geofence exit"))
        XCTAssertTrue(all.contains(.startGPS))
        XCTAssertEqual(m.state.phase, .probing)
        all += m.handle(.motion(MotionSample(kind: .automotive, confident: true, time: t0)))
        // Woken 150 m from the parking spot, then 600 s north at 15 m/s.
        for i in 0..<600 {
            all += m.handle(.location(fix(north: 150 + 15 * Double(i), at: Double(i), speed: 15)))
            if i == 1 { XCTAssertEqual(m.state.phase, .driving) }
        }
        // Parked: stationary fixes for 200 s.
        let stopNorth = 150 + 15 * 599.0
        for j in 0..<200 {
            all += m.handle(.location(fix(north: stopNorth, at: 600 + Double(j), speed: 0)))
        }
        let done = finishes(all)
        XCTAssertEqual(done.count, 1)
        guard let trip = done.first else { return }
        XCTAssertTrue(trip.backfilled)
        // 150 m straight backfill + 20% detour + 599 * 15 m of driving.
        XCTAssertEqual(trip.meters, 150 + 30 + 8985, accuracy: 15)
        XCTAssertEqual(trip.end, t0.addingTimeInterval(600))
        XCTAssertEqual(trip.start.timeIntervalSince(t0), -12, accuracy: 0.01)
        XCTAssertEqual(trip.points.first?.lat ?? 0, home.lat, accuracy: 1e-9)
        XCTAssertEqual(m.state.phase, .idle)
        XCTAssertTrue(all.contains(.stopGPS))
        XCTAssertEqual(m.state.parking?.lat ?? 0, fix(north: stopNorth, at: 0, speed: 0).lat, accuracy: 1e-7)
        XCTAssertTrue(all.contains { if case .armGeofence = $0 { return true } else { return false } })
    }

    func testShortDriveIsKept() {
        var m = parkedMachine()
        var all = m.handle(.wake(t0, "geofence exit"))
        for i in 0..<40 { all += m.handle(.location(fix(north: 10 * Double(i), at: Double(i), speed: 10))) }
        for j in 0..<200 { all += m.handle(.location(fix(north: 390, at: 40 + Double(j), speed: 0))) }
        let done = finishes(all)
        XCTAssertEqual(done.count, 1)
        XCTAssertEqual(done.first?.meters ?? 0, 390, accuracy: 10)
        XCTAssertEqual(done.first?.backfilled, false)
    }

    func testWalkingIsNotADrive() {
        var m = parkedMachine()
        var all = m.handle(.wake(t0, "significant change"))
        all += m.handle(.motion(MotionSample(kind: .walking, confident: true, time: t0)))
        for i in 0..<400 {
            all += m.handle(.location(fix(north: 1.4 * Double(i), at: Double(i), speed: 1.4)))
            all += m.handle(.tick(t0.addingTimeInterval(Double(i))))
            if m.state.phase == .idle { break } // GPS is off now; no more fixes arrive
        }
        XCTAssertTrue(finishes(all).isEmpty)
        XCTAssertEqual(m.state.phase, .idle)
        XCTAssertTrue(all.contains(.stopGPS))
        // The car didn't move, so the parking spot stays.
        XCTAssertEqual(m.state.parking?.lat ?? 0, home.lat, accuracy: 1e-9)
    }

    func testIdleProbeTimesOut() {
        var m = parkedMachine()
        var all = m.handle(.wake(t0, "significant change"))
        all += m.handle(.location(fix(north: 0, at: 1, speed: 0)))
        all += m.handle(.tick(t0.addingTimeInterval(301)))
        XCTAssertEqual(m.state.phase, .idle)
        XCTAssertTrue(finishes(all).isEmpty)
    }

    func testWalkingAwayEndsDriveAtTheStop() {
        var m = parkedMachine()
        var all = m.handle(.wake(t0, "geofence exit"))
        for i in 0..<120 { all += m.handle(.location(fix(north: 15 * Double(i), at: Double(i), speed: 15))) }
        let stopNorth = 15 * 119.0
        all += m.handle(.location(fix(north: stopNorth, at: 120, speed: 0)))
        all += m.handle(.motion(MotionSample(kind: .walking, confident: true, time: t0.addingTimeInterval(130))))
        for j in 0..<60 {
            all += m.handle(.location(fix(north: stopNorth + 1.4 * Double(j), at: 131 + Double(j), speed: 1.4)))
        }
        let done = finishes(all)
        XCTAssertEqual(done.count, 1)
        XCTAssertEqual(done.first?.end, t0.addingTimeInterval(120))
        XCTAssertEqual(done.first?.endReason, "walking")
        XCTAssertEqual(done.first?.meters ?? 0, 15 * 119, accuracy: 10)
    }

    func testTrafficStopInCarDoesNotEndEarly() {
        var m = parkedMachine()
        var all = m.handle(.wake(t0, "geofence exit"))
        for i in 0..<60 { all += m.handle(.location(fix(north: 15 * Double(i), at: Double(i), speed: 15))) }
        // Four minutes at a standstill while Core Motion keeps saying "automotive".
        for j in 0..<240 {
            let s = 60 + Double(j)
            if j % 30 == 0 { all += m.handle(.motion(MotionSample(kind: .automotive, confident: true, time: t0.addingTimeInterval(s)))) }
            all += m.handle(.location(fix(north: 15 * 59, at: s, speed: 0)))
        }
        XCTAssertEqual(m.state.phase, .driving)
        XCTAssertTrue(finishes(all).isEmpty)
    }

    func testSignalLossEndsAtLastFix() {
        var m = parkedMachine()
        var all = m.handle(.wake(t0, "geofence exit"))
        for i in 0..<100 { all += m.handle(.location(fix(north: 15 * Double(i), at: Double(i), speed: 15))) }
        all += m.handle(.tick(t0.addingTimeInterval(800)))
        let done = finishes(all)
        XCTAssertEqual(done.count, 1)
        XCTAssertEqual(done.first?.end, t0.addingTimeInterval(99))
    }

    func testSpikesAndBadFixesAreIgnored() {
        var m = parkedMachine()
        var all = m.handle(.wake(t0, "geofence exit"))
        for i in 0..<100 {
            all += m.handle(.location(fix(north: 15 * Double(i), at: Double(i), speed: 15)))
            if i == 50 {
                // 5 km jump in half a second, and a 300 m-accuracy fix.
                all += m.handle(.location(fix(north: 5000, at: 50.5, speed: 15)))
                all += m.handle(.location(fix(north: 9000, at: 50.7, speed: 15, acc: 300)))
            }
        }
        for j in 0..<200 { all += m.handle(.location(fix(north: 15 * 99, at: 100 + Double(j), speed: 0))) }
        XCTAssertEqual(finishes(all).first?.meters ?? 0, 15 * 99, accuracy: 10)
    }

    func testManualStartAndEnd() {
        var m = parkedMachine()
        var all = m.handle(.manualStart(t0))
        XCTAssertEqual(m.state.phase, .driving)
        for i in 0..<30 { all += m.handle(.location(fix(north: 10 * Double(i), at: Double(i), speed: 3))) }
        all += m.handle(.manualEnd(t0.addingTimeInterval(30)))
        XCTAssertEqual(finishes(all).count, 1)
        XCTAssertEqual(m.state.phase, .idle)
    }

    func testStateRoundTripsThroughPlist() throws {
        var m = parkedMachine()
        m.handle(.wake(t0, "geofence exit"))
        for i in 0..<5 { m.handle(.location(fix(north: 15 * Double(i), at: Double(i), speed: 15))) }
        let data = try PropertyListEncoder().encode(m.state)
        let back = try PropertyListDecoder().decode(TripState.self, from: data)
        XCTAssertEqual(back, m.state)
    }
}

final class TrackingHealthTests: XCTestCase {
    func testAllGood() {
        XCTAssertTrue(TrackingHealth.issues(HealthInput()).isEmpty)
    }

    func testWhileUsingAndImpreciseBlock() {
        var i = HealthInput()
        i.permission = .whenInUse
        i.precise = false
        i.downgradedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let issues = TrackingHealth.issues(i)
        XCTAssertEqual(issues.map(\.id), ["permission", "precise"])
        XCTAssertTrue(issues.allSatisfy(\.blocking))
        XCTAssertTrue(issues[0].detail.contains("Permission changed"))
    }

    func testDeniedSkipsPreciseAndServicesOffWins() {
        var i = HealthInput()
        i.permission = .denied
        i.precise = false
        XCTAssertEqual(TrackingHealth.issues(i).map(\.id), ["permission"])
        i.servicesOn = false
        XCTAssertEqual(TrackingHealth.issues(i).map(\.id), ["services"])
    }

    func testWarnings() {
        var i = HealthInput()
        i.motion = .denied
        i.backgroundRefreshOn = false
        i.lowPowerMode = true
        i.forceQuitAt = Date()
        let issues = TrackingHealth.issues(i)
        XCTAssertEqual(issues.map(\.id), ["motion", "refresh", "lowpower", "forcequit"])
        XCTAssertFalse(issues.contains(where: \.blocking))
        XCTAssertEqual(issues.last?.fix, .dismissForceQuit)
    }
}

final class LiveDriveTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testFirstUpdateAlwaysGoesThrough() {
        var th = LiveUpdateThrottle()
        XCTAssertTrue(th.shouldUpdate(miles: 0, now: t0))
    }

    func testSmallChangeWaitsForQuietInterval() {
        var th = LiveUpdateThrottle()
        _ = th.shouldUpdate(miles: 1.00, now: t0)
        XCTAssertFalse(th.shouldUpdate(miles: 1.02, now: t0.addingTimeInterval(10)))
        XCTAssertTrue(th.shouldUpdate(miles: 1.02, now: t0.addingTimeInterval(21)))
    }

    func testBigChangeGoesThroughButNotFasterThanMinInterval() {
        var th = LiveUpdateThrottle()
        _ = th.shouldUpdate(miles: 1.00, now: t0)
        XCTAssertFalse(th.shouldUpdate(miles: 1.20, now: t0.addingTimeInterval(2)))
        XCTAssertTrue(th.shouldUpdate(miles: 1.20, now: t0.addingTimeInterval(5)))
    }

    func testNoChangeNeverUpdatesEvenWhenQuiet() {
        var th = LiveUpdateThrottle()
        _ = th.shouldUpdate(miles: 2.0, now: t0)
        XCTAssertFalse(th.shouldUpdate(miles: 2.0, now: t0.addingTimeInterval(120)))
    }

    func testForceAlwaysGoesThrough() {
        var th = LiveUpdateThrottle()
        _ = th.shouldUpdate(miles: 2.0, now: t0)
        XCTAssertTrue(th.shouldUpdate(miles: 2.0, now: t0.addingTimeInterval(1), force: true))
    }

    func testResetStartsOver() {
        var th = LiveUpdateThrottle()
        _ = th.shouldUpdate(miles: 5.0, now: t0)
        th.reset()
        XCTAssertTrue(th.shouldUpdate(miles: 0, now: t0.addingTimeInterval(1)))
    }

    func testNoticeText() {
        let a = DriveNotices.logged(miles: 4.24, value: 3.2224, business: false)
        XCTAssertEqual(a.title, "Drive logged")
        XCTAssertEqual(a.body, "4.2 mi. $3.22 if business. Press and hold to sort it.")
        let b = DriveNotices.logged(miles: 10, value: 7.6, business: true)
        XCTAssertEqual(b.body, "10.0 mi. Business, $7.60")
        XCTAssertEqual(DriveNotices.detected().title, "Drive detected")
    }
}


final class WidgetSnapshotTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func drive(_ start: Date, miles: Double, _ cls: String, value: Double = 0, deleted: Bool = false,
                       from: String = "A", to: String = "B") -> SnapshotDrive {
        SnapshotDrive(startDate: start, endDate: start.addingTimeInterval(1200), startName: from, endName: to,
                      miles: miles, classification: cls, value: value, deleted: deleted)
    }

    func testMonthTotalsCountBusinessValueOnly() {
        let now = date(2026, 12, 16)
        let s = WidgetSnapshot.build(from: [
            drive(date(2026, 12, 1), miles: 10, "business", value: 7.6),
            drive(date(2026, 12, 2), miles: 5, "personal"),
            drive(date(2026, 12, 3), miles: 2.5, "unsorted"),
            drive(date(2026, 11, 30), miles: 40, "business", value: 30.4),
        ], now: now, calendar: cal)
        let dec = s.month(containing: now, calendar: cal)
        XCTAssertEqual(dec.miles, 17.5, accuracy: 0.001)
        XCTAssertEqual(dec.businessMiles, 10, accuracy: 0.001)
        XCTAssertEqual(dec.value, 7.6, accuracy: 0.001)
        let nov = s.month(containing: date(2026, 11, 15), calendar: cal)
        XCTAssertEqual(nov.miles, 40, accuracy: 0.001)
        XCTAssertEqual(s.months.map { $0.month }, [11, 12])
    }

    func testUnsortedCountsIgnoreTrashedDrives() {
        let s = WidgetSnapshot.build(from: [
            drive(date(2026, 12, 1), miles: 3, "unsorted"),
            drive(date(2026, 12, 2), miles: 4, "unsorted"),
            drive(date(2026, 12, 3), miles: 9, "unsorted", deleted: true),
            drive(date(2026, 12, 4), miles: 6, "business", value: 4.56),
        ], now: date(2026, 12, 16), calendar: cal)
        XCTAssertEqual(s.unsortedCount, 2)
        XCTAssertEqual(s.unsortedMiles, 7, accuracy: 0.001)
        XCTAssertEqual(s.month(containing: date(2026, 12, 20), calendar: cal).miles, 13, accuracy: 0.001)
    }

    func testLastDriveIsNewestFinishedNotTrashed() {
        let now = date(2026, 12, 16, 12)
        let s = WidgetSnapshot.build(from: [
            drive(date(2026, 12, 14), miles: 3, "personal", from: "Home", to: "Gym"),
            drive(date(2026, 12, 15), miles: 8, "business", value: 6, from: "Office", to: "Smith & Co"),
            drive(date(2026, 12, 16, 9), miles: 99, "unsorted", deleted: true),
        ], now: now, calendar: cal)
        XCTAssertEqual(s.lastDrive?.endName, "Smith & Co")
        XCTAssertEqual(s.lastDrive?.miles ?? 0, 8, accuracy: 0.001)
    }

    func testEmptyKeepsCurrentMonthAtZero() {
        let now = date(2026, 12, 16)
        let s = WidgetSnapshot.build(from: [], now: now, calendar: cal)
        XCTAssertEqual(s.months.count, 1)
        XCTAssertEqual(s.month(containing: now, calendar: cal).miles, 0)
        XCTAssertNil(s.lastDrive)
        XCTAssertEqual(s.unsortedCount, 0)
    }

    func testOnlyNewestMonthsKept() {
        var drives: [SnapshotDrive] = []
        for i in 0..<20 {
            let month = cal.date(byAdding: .month, value: -i, to: date(2026, 12, 10))!
            drives.append(drive(month, miles: Double(i + 1), "personal"))
        }
        let s = WidgetSnapshot.build(from: drives, now: date(2026, 12, 16), calendar: cal)
        XCTAssertEqual(s.months.count, WidgetSnapshot.monthsKept)
        XCTAssertEqual(s.months.last?.month, 12)
        XCTAssertEqual(s.months.last?.miles ?? 0, 1, accuracy: 0.001)
    }

    func testRolloverFindsNextMonth() {
        let s = WidgetSnapshot.build(from: [drive(date(2026, 12, 5), miles: 10, "personal")],
                                     now: date(2026, 12, 16), calendar: cal)
        let next = WidgetSnapshot.startOfNextMonth(after: date(2026, 12, 16), calendar: cal)
        XCTAssertEqual(next, date(2027, 1, 1, 0))
        XCTAssertEqual(s.month(containing: next!, calendar: cal).miles, 0)
    }

    func testCodableRoundTrip() throws {
        let s = WidgetSnapshot.build(from: [drive(date(2026, 12, 5), miles: 10, "business", value: 7.6)],
                                     now: date(2026, 12, 16), calendar: cal)
        let back = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    func testText() {
        XCTAssertEqual(WidgetText.miles(12.34), "12.3")
        XCTAssertEqual(WidgetText.miles(1234.6), "1235")
        XCTAssertEqual(WidgetText.money(7.6), "$7.60")
        XCTAssertEqual(WidgetText.route(start: "Home", end: "Office"), "Home to Office")
        XCTAssertEqual(WidgetText.route(start: "", end: ""), "Drive")
        XCTAssertEqual(WidgetText.toSortLabel(0), "All sorted")
        XCTAssertEqual(WidgetText.toSortLabel(3), "3 to sort")
    }
}
