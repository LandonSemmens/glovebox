import XCTest
@testable import GloveboxCore

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    c.firstWeekday = 1
    c.locale = Locale(identifier: "en_US_POSIX")
    return c
}()

/// December 2026: the 14th is a Monday, the 12th a Saturday, the 13th a Sunday.
private func date(_ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: min))!
}

private let home = (lat: 33.5, lon: -86.8)

/// A point `north` / `east` meters from home.
private func pt(_ north: Double, _ east: Double) -> (lat: Double, lon: Double) {
    Geo.offset(lat: home.lat, lon: home.lon, north: north, east: east)
}

private func endpoints(from a: (lat: Double, lon: Double), to b: (lat: Double, lon: Double),
                       _ sn: String = "", _ en: String = "") -> Endpoints {
    Endpoints(startLat: a.lat, startLon: a.lon, endLat: b.lat, endLon: b.lon, startName: sn, endName: en)
}

private let office = pt(5000, 0)
private let shop = pt(0, 8000)

final class WorkHoursTests: XCTestCase {
    func testWeekdayHoursAreWorkTime() {
        XCTAssertEqual(cal.component(.weekday, from: date(14)), 2, "the 14th is a Monday")
        let w = WorkSchedule(enabled: true)
        XCTAssertTrue(w.isWorkTime(date(14, 9, 0), calendar: cal))
        XCTAssertTrue(w.isWorkTime(date(14, 16, 59), calendar: cal))
        XCTAssertFalse(w.isWorkTime(date(14, 8, 59), calendar: cal))
        XCTAssertFalse(w.isWorkTime(date(14, 17, 0), calendar: cal))
        XCTAssertFalse(w.isWorkTime(date(12, 10, 0), calendar: cal), "Saturday")
        XCTAssertFalse(w.isWorkTime(date(13, 10, 0), calendar: cal), "Sunday")
    }

    func testDaysMaskEditing() {
        var mask = WorkSchedule.mondayToFriday
        XCTAssertTrue(WorkSchedule(daysMask: mask).isWorkDay(2))
        XCTAssertFalse(WorkSchedule(daysMask: mask).isWorkDay(1))
        mask = WorkSchedule.setting(7, on: true, in: mask)
        XCTAssertTrue(WorkSchedule(daysMask: mask).isWorkDay(7))
        mask = WorkSchedule.setting(2, on: false, in: mask)
        XCTAssertFalse(WorkSchedule(daysMask: mask).isWorkDay(2))
        XCTAssertEqual(WorkSchedule.setting(9, on: true, in: mask), mask, "bad weekday changes nothing")
    }

    func testNightShiftRunsPastMidnight() {
        let w = WorkSchedule(enabled: true, daysMask: WorkSchedule.mondayToFriday, startMinute: 22 * 60, endMinute: 6 * 60)
        XCTAssertTrue(w.isWorkTime(date(14, 23, 0), calendar: cal), "Monday night")
        XCTAssertTrue(w.isWorkTime(date(15, 2, 0), calendar: cal), "Tuesday 2 AM is Monday's shift")
        XCTAssertFalse(w.isWorkTime(date(14, 2, 0), calendar: cal), "Monday 2 AM is Sunday's shift")
        XCTAssertFalse(w.isWorkTime(date(14, 12, 0), calendar: cal))
    }

    func testSummary() {
        XCTAssertEqual(WorkSchedule(enabled: true).summary(), "9:00 AM to 5:00 PM, Mon Tue Wed Thu Fri")
    }
}

final class PlaceTests: XCTestCase {
    private let spots = [
        NamedSpot(id: 0, name: "Office", lat: office.lat, lon: office.lon, radius: 150, kind: .business, purpose: "Between Offices"),
        NamedSpot(id: 1, name: "Home", lat: home.lat, lon: home.lon, radius: 100, kind: .personal),
        NamedSpot(id: 2, name: "Gym", lat: shop.lat, lon: shop.lon, radius: 100),
    ]

    func testInsideAndOutsideRadius() {
        let near = Geo.offset(lat: office.lat, lon: office.lon, north: 120, east: 0)
        XCTAssertEqual(PlaceMatcher.match(lat: near.lat, lon: near.lon, in: spots)?.name, "Office")
        let far = Geo.offset(lat: office.lat, lon: office.lon, north: 200, east: 0)
        XCTAssertNil(PlaceMatcher.match(lat: far.lat, lon: far.lon, in: spots))
    }

    func testOverlapPicksDeeperSpot() {
        let a = NamedSpot(id: 0, name: "Campus", lat: home.lat, lon: home.lon, radius: 500)
        let inner = Geo.offset(lat: home.lat, lon: home.lon, north: 100, east: 0)
        let b = NamedSpot(id: 1, name: "Lab", lat: inner.lat, lon: inner.lon, radius: 60)
        let p = Geo.offset(lat: inner.lat, lon: inner.lon, north: 10, east: 0)
        XCTAssertEqual(PlaceMatcher.match(lat: p.lat, lon: p.lon, in: [a, b])?.name, "Lab")
    }

    func testOnlyPlacesWithADefaultSpeak() {
        let toOffice = PlaceMatcher.candidates(for: endpoints(from: shop, to: office), spots: spots)
        XCTAssertEqual(toOffice.count, 1, "the gym has no default purpose")
        XCTAssertEqual(toOffice[0].reason, "Place: Office")
        XCTAssertEqual(toOffice[0].kind, .business)
        XCTAssertEqual(toOffice[0].purpose, "Between Offices")
        XCTAssertEqual(toOffice[0].confidence, SortConfidence.placeDefault)
        XCTAssertTrue(PlaceMatcher.candidates(for: endpoints(from: office, to: shop), spots: spots)[0].confidence
                      == SortConfidence.placeStartOnly, "leaving a place is a little weaker")
        XCTAssertTrue(PlaceMatcher.candidates(for: Endpoints(startName: "a", endName: "b"), spots: spots).isEmpty)
    }
}

final class RouteTests: XCTestCase {
    private func h(_ e: Endpoints, _ k: LogKind, _ purpose: String = "", client: String = "") -> HistoryDrive {
        HistoryDrive(endpoints: e, kind: k, purpose: purpose, client: client, miles: 10)
    }
    private let there = endpoints(from: home, to: office)
    private var back: Endpoints { endpoints(from: office, to: home) }

    func testSameRouteEitherDirectionAndNearbyPoints() {
        XCTAssertTrue(RouteMatcher.sameRoute(there, back))
        let nudged = endpoints(from: pt(100, 0), to: pt(5100, 0))
        XCTAssertTrue(RouteMatcher.sameRoute(there, nudged))
        let farEnd = endpoints(from: home, to: pt(5600, 0))
        XCTAssertFalse(RouteMatcher.sameRoute(there, farEnd))
        XCTAssertFalse(RouteMatcher.sameRoute(there, endpoints(from: home, to: shop)))
    }

    func testNamesMatchWhenThereAreNoCoordinates() {
        let a = Endpoints(startName: "Home", endName: "Smith & Co")
        let b = Endpoints(startName: " smith & co ", endName: "HOME")
        XCTAssertTrue(RouteMatcher.sameRoute(a, b))
        XCTAssertFalse(RouteMatcher.sameRoute(a, Endpoints(startName: "Home", endName: "Bank")))
        XCTAssertFalse(RouteMatcher.sameRoute(Endpoints(), Endpoints()), "empty names never match")
    }

    func testOneEarlierDriveIsNotEnough() {
        XCTAssertNil(RouteMatcher.candidate(for: there, history: [h(back, .business, "Customer Visit")]))
    }

    func testConfidenceGrowsWithRepeats() {
        let two = [h(back, .business, "Customer Visit"), h(there, .business, "Customer Visit")]
        let c2 = RouteMatcher.candidate(for: there, history: two)
        XCTAssertEqual(c2?.confidence ?? 0, 0.7, accuracy: 1e-9)
        XCTAssertEqual(c2?.purpose, "Customer Visit")
        XCTAssertEqual(c2?.reason, "Frequent route")
        XCTAssertEqual(c2?.kind, .business)
        let three = two + [h(there, .business, "Customer Visit")]
        XCTAssertEqual(RouteMatcher.candidate(for: there, history: three)?.confidence ?? 0, 0.8, accuracy: 1e-9)
        let five = three + [h(there, .business, "Customer Visit"), h(back, .business, "Customer Visit")]
        XCTAssertEqual(RouteMatcher.candidate(for: there, history: five)?.confidence ?? 0, 0.88, accuracy: 1e-9)
    }

    func testSplitHistoryLowersOrDropsConfidence() {
        let three1 = [h(there, .business), h(there, .business), h(there, .business), h(there, .personal)]
        let c = RouteMatcher.candidate(for: there, history: three1)
        XCTAssertEqual(c?.confidence ?? 0, 0.8 * 0.75, accuracy: 1e-9)
        let even = [h(there, .business), h(there, .business), h(there, .personal), h(there, .personal)]
        XCTAssertNil(RouteMatcher.candidate(for: there, history: even))
    }

    func testPersonalRoutesAndMostCommonPurposeAndClient() {
        let hist = [h(there, .business, "Meeting", client: ""), h(there, .business, "Customer Visit", client: "Smith"),
                    h(there, .business, "Customer Visit", client: "Smith"), h(endpoints(from: shop, to: home), .personal, "Commute")]
        let c = RouteMatcher.candidate(for: there, history: hist)
        XCTAssertEqual(c?.purpose, "Customer Visit")
        XCTAssertEqual(c?.client, "Smith")
        let commute = [h(there, .personal, "Commute"), h(back, .personal, "Commute")]
        XCTAssertEqual(RouteMatcher.candidate(for: there, history: commute)?.kind, .personal)
    }

    func testUnsortedHistoryIsIgnored() {
        XCTAssertNil(RouteMatcher.candidate(for: there, history: [h(there, .unsorted), h(there, .unsorted), h(there, .unsorted)]))
    }

    func testClusters() {
        let hist = [h(Endpoints(startLat: home.lat, startLon: home.lon, endLat: office.lat, endLon: office.lon,
                                startName: "Home", endName: "Office"), .business, "Business"),
                    h(back, .business, "Business"), h(there, .business, "Meeting"),
                    h(endpoints(from: home, to: shop), .personal), h(endpoints(from: shop, to: pt(0, 16000)), .personal)]
        let cl = RouteClusterer.clusters(from: hist)
        XCTAssertEqual(cl.count, 1, "only the repeated route shows")
        XCTAssertEqual(cl[0].count, 3)
        XCTAssertEqual(cl[0].business, 3)
        XCTAssertEqual(cl[0].dominantKind, .business)
        XCTAssertEqual(cl[0].purpose, "Business")
        XCTAssertEqual(cl[0].startName, "Home")
        XCTAssertEqual(cl[0].miles, 10, accuracy: 1e-9)
        XCTAssertEqual(RouteClusterer.clusters(from: hist, minimum: 1).count, 3)
    }
}

final class CalendarTests: XCTestCase {
    private func ev(_ title: String, at p: (lat: Double, lon: Double)?, start: Date, end: Date, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(title: title, start: start, end: end, lat: p?.lat, lon: p?.lon, isAllDay: allDay)
    }
    private func facts(start: Date, end: Date, from: (lat: Double, lon: Double) = home,
                       to: (lat: Double, lon: Double) = office) -> DriveFacts {
        DriveFacts(endpoints: endpoints(from: from, to: to), start: start, end: end)
    }

    func testArrivalBeforeEventMatches() {
        let e = ev("Lunch with Dana", at: pt(5100, 0), start: date(14, 12), end: date(14, 13))
        let c = CalendarMatcher.candidate(for: facts(start: date(14, 11, 20), end: date(14, 11, 45)), events: [e], clients: [])
        XCTAssertEqual(c?.kind, .business)
        XCTAssertEqual(c?.reason, "Calendar: Lunch with Dana")
        XCTAssertEqual(c?.confidence ?? 0, SortConfidence.calendarArrival, accuracy: 1e-9)
        XCTAssertLessThan(c?.confidence ?? 1, SortConfidence.autoThreshold, "an unnamed client never sorts on its own")
    }

    func testClientNameInTitleRaisesConfidenceAndAttaches() {
        let e = ev("Walkthrough at Smith & Co", at: office, start: date(14, 12), end: date(14, 13))
        let c = CalendarMatcher.candidate(for: facts(start: date(14, 11, 30), end: date(14, 11, 50)), events: [e],
                                          clients: ["Jones", "Smith & Co", "Smith"])
        XCTAssertEqual(c?.client, "Smith & Co", "longest name wins")
        XCTAssertEqual(c?.reason, "Calendar: Smith & Co")
        XCTAssertEqual(c?.purpose, "Customer Visit")
        XCTAssertGreaterThanOrEqual(c?.confidence ?? 0, SortConfidence.autoThreshold)
    }

    func testTooEarlyTooFarAllDayAndNoLocationDoNotMatch() {
        let at = ev("Meet", at: office, start: date(14, 12), end: date(14, 13))
        XCTAssertNil(CalendarMatcher.candidate(for: facts(start: date(14, 9), end: date(14, 10)), events: [at], clients: []), "3 hours early")
        XCTAssertNil(CalendarMatcher.candidate(for: facts(start: date(14, 11), end: date(14, 14)), events: [at], clients: []), "after it ended")
        XCTAssertNil(CalendarMatcher.candidate(for: facts(start: date(14, 11), end: date(14, 11, 30), to: shop), events: [at], clients: []))
        let allDay = ev("Conference", at: office, start: date(14, 0), end: date(15, 0), allDay: true)
        XCTAssertNil(CalendarMatcher.candidate(for: facts(start: date(14, 11), end: date(14, 11, 30)), events: [allDay], clients: []))
        let nowhere = ev("Call", at: nil, start: date(14, 12), end: date(14, 13))
        XCTAssertNil(CalendarMatcher.candidate(for: facts(start: date(14, 11), end: date(14, 11, 30)), events: [nowhere], clients: []))
    }

    func testLeavingAnEventMatchesButWeaker() {
        let e = ev("Install at Smith", at: office, start: date(14, 9), end: date(14, 11))
        let leave = facts(start: date(14, 11, 20), end: date(14, 11, 50), from: office, to: home)
        let c = CalendarMatcher.candidate(for: leave, events: [e], clients: [])
        XCTAssertEqual(c?.confidence ?? 0, SortConfidence.calendarDeparture, accuracy: 1e-9)
        XCTAssertNil(CalendarMatcher.candidate(for: facts(start: date(14, 13), end: date(14, 13, 30), from: office, to: home), events: [e], clients: []),
                     "two hours after")
    }

    func testClosestEventWinsAndArrivalBeatsDeparture() {
        let early = ev("Early", at: office, start: date(14, 10), end: date(14, 10, 30))
        let late = ev("Late", at: office, start: date(14, 12), end: date(14, 13))
        let c = CalendarMatcher.candidate(for: facts(start: date(14, 11, 20), end: date(14, 11, 50)), events: [early, late], clients: [])
        XCTAssertEqual(c?.reason, "Calendar: Late")
    }

    func testLongTitleIsShortened() {
        XCTAssertEqual(CalendarMatcher.shortTitle("A very long meeting title that keeps going", limit: 12), "A very long…")
        XCTAssertEqual(CalendarMatcher.shortTitle("  "), "event")
    }
}

final class EngineTests: XCTestCase {
    private func facts(_ s: Date = date(14, 10), _ e: Date = date(14, 10, 30),
                       from: (lat: Double, lon: Double) = home, to: (lat: Double, lon: Double) = office) -> DriveFacts {
        DriveFacts(endpoints: endpoints(from: from, to: to), start: s, end: e)
    }
    private func hist(_ n: Int, _ k: LogKind, _ purpose: String = "", client: String = "") -> [HistoryDrive] {
        (0..<n).map { _ in HistoryDrive(endpoints: endpoints(from: home, to: office), kind: k, purpose: purpose, client: client) }
    }

    func testNothingKnownMeansNoSuggestion() {
        XCTAssertNil(SortEngine.suggest(for: facts(), SortContext(), calendar: cal))
    }

    func testWorkHoursAloneSuggestsButNeverAutoSorts() {
        var ctx = SortContext()
        ctx.schedule = WorkSchedule(enabled: true)
        let s = SortEngine.suggest(for: facts(), ctx, calendar: cal)
        XCTAssertEqual(s?.kind, .business)
        XCTAssertEqual(s?.reason, "Work hours")
        XCTAssertEqual(s?.autoSortable, false)
        XCTAssertNil(SortEngine.suggest(for: facts(date(14, 20), date(14, 20, 30)), ctx, calendar: cal), "after hours, personal not asked for")
        ctx.schedule.personalOutside = true
        let p = SortEngine.suggest(for: facts(date(14, 20), date(14, 20, 30)), ctx, calendar: cal)
        XCTAssertEqual(p?.kind, .personal)
        XCTAssertEqual(p?.reason, "Outside work hours")
        XCTAssertEqual(p?.autoSortable, false)
    }

    func testRepeatedRouteWithThreeDrivesAutoSorts() {
        var ctx = SortContext()
        ctx.history = hist(3, .business, "Customer Visit", client: "Smith")
        let s = SortEngine.suggest(for: facts(), ctx, calendar: cal)
        XCTAssertEqual(s?.reason, "Frequent route")
        XCTAssertEqual(s?.purpose, "Customer Visit")
        XCTAssertEqual(s?.client, "Smith")
        XCTAssertEqual(s?.autoSortable, true)
        ctx.history = hist(2, .business)
        XCTAssertEqual(SortEngine.suggest(for: facts(), ctx, calendar: cal)?.autoSortable, false, "two drives is a suggestion only")
        ctx.useRoutes = false
        XCTAssertNil(SortEngine.suggest(for: facts(), ctx, calendar: cal))
    }

    func testPlaceBeatsRouteAndWorkHours() {
        var ctx = SortContext()
        ctx.spots = [NamedSpot(id: 0, name: "Office", lat: office.lat, lon: office.lon, radius: 150, kind: .business, purpose: "Between Offices")]
        ctx.history = hist(3, .business, "Meeting")
        ctx.schedule = WorkSchedule(enabled: true)
        let s = SortEngine.suggest(for: facts(), ctx, calendar: cal)
        XCTAssertEqual(s?.reason, "Place: Office")
        XCTAssertEqual(s?.purpose, "Between Offices")
        XCTAssertEqual(s?.autoSortable, true)
    }

    func testCalendarWithClientBeatsRoute() {
        var ctx = SortContext()
        ctx.history = hist(3, .business, "Meeting")
        ctx.clientNames = ["Smith"]
        ctx.events = [CalendarEvent(title: "Smith estimate", start: date(14, 11), end: date(14, 12), lat: office.lat, lon: office.lon)]
        let s = SortEngine.suggest(for: facts(date(14, 10), date(14, 10, 40)), ctx, calendar: cal)
        XCTAssertEqual(s?.reason, "Calendar: Smith")
        XCTAssertEqual(s?.client, "Smith")
    }

    func testClientIsBorrowedFromAnAgreeingRule() {
        var ctx = SortContext()
        ctx.spots = [NamedSpot(id: 0, name: "Office", lat: office.lat, lon: office.lon, radius: 150, kind: .business)]
        ctx.history = hist(3, .business, "Customer Visit", client: "Smith")
        let s = SortEngine.suggest(for: facts(), ctx, calendar: cal)
        XCTAssertEqual(s?.reason, "Place: Office")
        XCTAssertEqual(s?.client, "Smith")
        XCTAssertEqual(s?.purpose, "Customer Visit")
    }

    func testStrongDisagreementIsAConflictAndNeverAutoSorts() {
        var ctx = SortContext()
        ctx.spots = [NamedSpot(id: 0, name: "Home", lat: office.lat, lon: office.lon, radius: 150, kind: .personal)]
        ctx.history = hist(4, .business, "Business")
        let s = SortEngine.suggest(for: facts(), ctx, calendar: cal)
        XCTAssertEqual(s?.kind, .personal, "the place has the higher confidence")
        XCTAssertEqual(s?.conflict, true)
        XCTAssertEqual(s?.autoSortable, false)
    }

    func testClientTotals() {
        func row(_ client: String, _ tenths: Int, _ cents: Int) -> ReportRow {
            ReportRow(date: date(14), endDate: date(14), from: "", to: "", kind: .business, purpose: "", client: client,
                      vehicle: "", notes: "", milesTenths: tenths, rateMilli: 760, valueCents: cents, parkingCents: 0, tollsCents: 0)
        }
        XCTAssertTrue(ClientTotals.build(rows: [row("", 100, 760)]).isEmpty)
        let t = ClientTotals.build(rows: [row("", 500, 3800), row("Smith", 100, 760), row("Jones", 300, 2280), row("Smith", 250, 1900)])
        XCTAssertEqual(t.map(\.name), ["Smith", "Jones", "No client"], "biggest client first, no-client last")
        XCTAssertEqual(t[0].drives, 2)
        XCTAssertEqual(t[0].milesTenths, 350)
        XCTAssertEqual(t[0].valueCents, 2660)
    }

    func testReportCarriesClientTotalsIntoCSV() {
        func drive(_ client: String, _ miles: Double) -> LogDrive {
            LogDrive(startDate: date(14, 9), endDate: date(14, 10), startName: "A", endName: "B", miles: miles,
                     kind: .business, purpose: "Customer Visit", client: client)
        }
        let range = ReportRange.month(MonthKey(year: 2026, month: 12), calendar: cal)
        let none = MileageReport.build(drives: [drive("", 10)], range: range, scope: .business, calendar: cal)
        XCTAssertTrue(none.clients.isEmpty)
        XCTAssertFalse(ReportCSV.make(none, calendar: cal).contains("By client"))

        let r = MileageReport.build(drives: [drive("Smith, Inc", 10), drive("Smith, Inc", 5.04), drive("", 2)],
                                    range: range, scope: .business, calendar: cal)
        XCTAssertEqual(r.clients.count, 2)
        let lines = ReportCSV.make(r, calendar: cal).components(separatedBy: "\r\n")
        XCTAssertTrue(lines.contains("By client,Drives,Miles,Value ($)"))
        XCTAssertTrue(lines.contains("\"Smith, Inc\",2,15.0,11.40"), lines.joined(separator: "|"))
        XCTAssertTrue(lines.contains("No client,1,2.0,1.52"), lines.joined(separator: "|"))
    }
}
