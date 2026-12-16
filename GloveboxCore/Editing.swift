import Foundation

// Pure logic behind drive editing (Phase 7): rebuilding a timed track from a stored route,
// finding the places a drive paused, splitting at a point or a stop, joining drives,
// round trips, moving a start or end point, and the undo stack. No SwiftData, no MapKit,
// so all of it is unit tested by `swift test` in CI.

// MARK: - Timed track

enum Track {
    /// Points with times from a stored route. Routes saved since Phase 7 carry a time per point
    /// (`times`, seconds since 1970). Older routes have none, so times are spread between the
    /// drive's start and end by distance along the route (as if driven at an even speed).
    /// Times are kept inside [start, end] and never go backwards.
    static func points(coordinates c: [Double], times: [Double], start: Date, end: Date) -> [GeoPoint] {
        let n = c.count / 2
        guard n > 0 else { return [] }
        let end = max(end, start)
        var pts = (0..<n).map { GeoPoint(lat: c[2 * $0], lon: c[2 * $0 + 1], time: start) }
        if times.count == n {
            for i in 0..<n { pts[i].time = Date(timeIntervalSince1970: times[i]) }
        } else {
            var cum = [0.0]
            for i in 1..<n { cum.append(cum[i - 1] + Geo.distance(pts[i - 1], pts[i])) }
            let total = cum[n - 1]
            let span = end.timeIntervalSince(start)
            for i in 0..<n {
                let f = total > 0 ? cum[i] / total : (n > 1 ? Double(i) / Double(n - 1) : 0)
                pts[i].time = start.addingTimeInterval(span * f)
            }
        }
        var last = start
        for i in 0..<n {
            var t = min(max(pts[i].time, start), end)
            if t < last { t = last }
            pts[i].time = t
            last = t
        }
        return pts
    }

    /// Seconds since 1970 for each point, as the Route model stores them.
    static func times(_ points: [GeoPoint]) -> [Double] { points.map { $0.time.timeIntervalSince1970 } }

    /// Distance along the route from the first point to each point, in meters.
    static func cumulative(_ points: [GeoPoint]) -> [Double] {
        var out = [Double](repeating: 0, count: points.count)
        for i in points.indices.dropFirst() { out[i] = out[i - 1] + Geo.distance(points[i - 1], points[i]) }
        return out
    }
}

// MARK: - Stops on a route

struct RouteStop: Equatable {
    /// Index of the first and last point of the pause (equal for a single point).
    var arriveIndex: Int
    var leaveIndex: Int
    var arrive: Date
    var leave: Date
    var lat: Double
    var lon: Double
    var duration: TimeInterval { leave.timeIntervalSince(arrive) }
}

enum StopFinder {
    /// Places the car stayed within `radius` meters for at least `minDuration` seconds
    /// (stay-point detection, Li et al. 2008). Pauses within `edgeMeters` of either end of the
    /// route are left out: they are the drive's own start and end, not a stop along the way.
    /// The tracker only stores a point once the car moves, so a pause shows up either as a run
    /// of points close together or as two neighbours far apart in time.
    static func stops(_ points: [GeoPoint], radius: Double = 80, minDuration: TimeInterval = 90,
                      edgeMeters: Double = 150) -> [RouteStop] {
        let n = points.count
        guard n >= 3 else { return [] }
        let cum = Track.cumulative(points)
        let total = cum[n - 1]
        var out: [RouteStop] = []
        var i = 0
        while i < n - 1 {
            var j = i + 1
            while j < n, Geo.distance(points[i], points[j]) <= radius { j += 1 }
            let last = j - 1
            if last > i, points[last].time.timeIntervalSince(points[i].time) >= minDuration {
                let arrive = i, leave = last
                if arrive >= 1, leave <= n - 2, cum[arrive] >= edgeMeters, total - cum[leave] >= edgeMeters {
                    let slice = points[arrive...leave]
                    let lat = slice.map(\.lat).reduce(0, +) / Double(slice.count)
                    let lon = slice.map(\.lon).reduce(0, +) / Double(slice.count)
                    out.append(RouteStop(arriveIndex: arrive, leaveIndex: leave, arrive: points[arrive].time,
                                         leave: points[leave].time, lat: lat, lon: lon))
                }
                i = j
            } else {
                i += 1
            }
        }
        return out
    }
}

// MARK: - Split

struct SplitResult: Equatable {
    var first: [GeoPoint]
    var second: [GeoPoint]
    var firstMiles: Double
    var secondMiles: Double
    /// When the first half ends and the second half starts (the stop in between, if any).
    var firstEnd: Date
    var secondStart: Date
}

enum DriveSplit {
    /// Whether a split that ends the first half at `endFirst` and starts the second at
    /// `startSecond` leaves both halves with a real piece of route.
    static func canSplit(pointCount n: Int, endFirst: Int, startSecond: Int) -> Bool {
        endFirst >= 1 && startSecond <= n - 2 && endFirst <= startSecond
    }

    /// Splits a timed route. The first half is points 0...endFirst, the second startSecond...last
    /// (pass the same index twice to split at one point). The drive's recorded `miles` are shared
    /// out by route length, so a backfilled first stretch or a hand-typed total is kept whole.
    static func split(_ points: [GeoPoint], miles: Double, endFirst: Int, startSecond: Int) -> SplitResult? {
        guard canSplit(pointCount: points.count, endFirst: endFirst, startSecond: startSecond) else { return nil }
        let a = Array(points[0...endFirst])
        let b = Array(points[startSecond...])
        let la = Geo.pathLength(a), lb = Geo.pathLength(b)
        var share: Double
        if la + lb > 0 {
            share = la / (la + lb)
        } else {
            let ta = a.last!.time.timeIntervalSince(a[0].time)
            let tb = b.last!.time.timeIntervalSince(b[0].time)
            share = ta + tb > 0 ? ta / (ta + tb) : 0.5
        }
        share = min(1, max(0, share))
        let m1 = miles * share
        return SplitResult(first: a, second: b, firstMiles: m1, secondMiles: max(0, miles - m1),
                           firstEnd: a.last!.time, secondStart: b[0].time)
    }

    /// Route index nearest to a tapped spot, limited to points a split can use (1...n-2).
    static func nearestSplitIndex(_ points: [GeoPoint], lat: Double, lon: Double) -> Int? {
        guard points.count >= 3 else { return nil }
        var best = 1, bestD = Double.infinity
        for i in 1...(points.count - 2) {
            let d = Geo.distance(points[i].lat, points[i].lon, lat, lon)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }
}

// MARK: - Join

struct JoinPart: Equatable {
    var start: Date
    var end: Date
    var miles: Double
    var points: [GeoPoint]
}

struct JoinResult: Equatable {
    var start: Date
    var end: Date
    var miles: Double
    var points: [GeoPoint]
}

enum DriveJoin {
    /// Drives in time order become one: the earliest start, the latest end, miles added up,
    /// routes laid end to end (a drive with no route adds no points).
    static func join(_ parts: [JoinPart]) -> JoinResult? {
        guard parts.count >= 2 else { return nil }
        let sorted = parts.sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
        return JoinResult(start: sorted[0].start, end: sorted.map(\.end).max()!,
                          miles: sorted.map(\.miles).reduce(0, +), points: sorted.flatMap(\.points))
    }

    /// True when the chosen drives sit next to each other in time, with no other drive between
    /// them. `positions` are the chosen drives' places in the list of all drives sorted by start.
    static func areConsecutive(_ positions: [Int]) -> Bool {
        let p = Set(positions).sorted()
        guard p.count >= 2, p.count == positions.count else { return false }
        return p.last! - p.first! == p.count - 1
    }
}

// MARK: - Round trip

enum RoundTrip {
    /// Turning the round trip on doubles the miles (the return leg is added); turning it off
    /// halves them back. Turning it on twice, or off twice, changes nothing.
    static func miles(_ miles: Double, was: Bool, now: Bool) -> Double {
        if was == now { return miles }
        return now ? miles * 2 : miles / 2
    }

    /// How the end of a round trip reads in lists and reports.
    static func label(_ endName: String) -> String {
        (endName.isEmpty ? "Unknown" : endName) + " (round trip)"
    }
}

// MARK: - Moving the start or end point

enum Endpoint: String { case start, end }

struct EndpointMove: Equatable {
    var points: [GeoPoint]
    var miles: Double
    /// Meters of recorded route dropped, and meters of new leg added (already including the
    /// road allowance), for the on-screen explanation.
    var removedMeters: Double
    var addedMeters: Double
    /// True when the new spot lies on the route itself, so the route was only shortened.
    var onRoute: Bool
}

enum EndpointEditor {
    /// A spot this close to the route counts as on it.
    static let snapMeters = 40.0
    /// Roads are longer than a straight line; the same allowance the tracker uses for backfill.
    static let detour = 1.2

    /// Moves the start or end of a timed route to a new spot and recomputes the miles.
    ///
    /// The route is cut at its point nearest the new spot (searched only in the half of the route
    /// on that end, so a loop that comes back home can't be cut in the wrong place), and a leg is
    /// added from that point to the new spot. On the route (within 40 m) the leg is the short
    /// straight hop; off the route it is the straight line plus 20% for roads. Miles change by
    /// exactly what was added minus the route that was dropped, so a backfilled first stretch or a
    /// hand-typed total stays otherwise untouched. The new point keeps the old end's time.
    static func move(_ points: [GeoPoint], _ which: Endpoint, lat: Double, lon: Double, miles: Double) -> EndpointMove? {
        let n = points.count
        guard n >= 2 else { return nil }
        let cum = Track.cumulative(points)
        let total = cum[n - 1]
        var best = which == .end ? n - 1 : 0, bestD = Double.infinity
        for i in 0..<n {
            let inHalf = which == .end ? cum[i] >= total / 2 : cum[i] <= total / 2
            guard inHalf else { continue }
            let d = Geo.distance(points[i].lat, points[i].lon, lat, lon)
            if d < bestD { bestD = d; best = i }
        }
        let onRoute = bestD <= snapMeters
        let leg = onRoute ? bestD : bestD * detour
        var out: [GeoPoint]
        let removed: Double
        if which == .end {
            removed = total - cum[best]
            out = Array(points[0...best])
            out.append(GeoPoint(lat: lat, lon: lon, time: points[n - 1].time))
        } else {
            removed = cum[best]
            out = [GeoPoint(lat: lat, lon: lon, time: points[0].time)]
            out.append(contentsOf: points[best...])
        }
        let newMiles = max(0, miles + Geo.miles(fromMeters: leg - removed))
        return EndpointMove(points: out, miles: newMiles, removedMeters: removed, addedMeters: leg, onRoute: onRoute)
    }
}

// MARK: - Undo

/// The last few edits, newest on top. The app keeps one in memory; each entry holds what it
/// needs to put the drives back.
struct UndoStack<Entry> {
    var limit: Int
    private(set) var entries: [(label: String, entry: Entry)] = []

    init(limit: Int = 20) { self.limit = max(1, limit) }

    var isEmpty: Bool { entries.isEmpty }
    var count: Int { entries.count }
    /// "Split drive", "Sorted as Business", ... for the Undo button.
    var topLabel: String? { entries.last?.label }

    mutating func push(_ label: String, _ entry: Entry) {
        entries.append((label, entry))
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
    }

    mutating func pop() -> (label: String, entry: Entry)? { entries.popLast() }

    mutating func clear() { entries.removeAll() }

    /// Rewrites every entry, e.g. to point old records at a drive that undo recreated.
    mutating func update(_ change: (inout Entry) -> Void) {
        for i in entries.indices { change(&entries[i].entry) }
    }
}

// MARK: - Expenses

enum ExpenseCategory: String, CaseIterable {
    case parking, toll, gas, other
}

struct ExpenseItem: Equatable {
    var kind: ExpenseCategory
    var amount: Double
}

struct ExpenseTotals: Equatable {
    var parkingCents = 0
    var tollsCents = 0
    var gasCents = 0
    var otherCents = 0
    var totalCents: Int { parkingCents + tollsCents + gasCents + otherCents }

    static func cents(_ dollars: Double) -> Int { Int((dollars * 100).rounded()) }

    /// Each expense is rounded to the cent first, so totals match the amounts shown.
    static func of(_ items: [ExpenseItem]) -> ExpenseTotals {
        var t = ExpenseTotals()
        for e in items {
            let c = max(0, cents(e.amount))
            switch e.kind {
            case .parking: t.parkingCents += c
            case .toll: t.tollsCents += c
            case .gas: t.gasCents += c
            case .other: t.otherCents += c
            }
        }
        return t
    }

    /// Dollars per kind, for `LogDrive`.
    var dollars: (parking: Double, tolls: Double, gas: Double, other: Double) {
        (Double(parkingCents) / 100, Double(tollsCents) / 100, Double(gasCents) / 100, Double(otherCents) / 100)
    }
}

/// Parses an amount typed on a phone keypad: "12.50", "12,50", "$12.50".
func parseAmount(_ text: String) -> Double? {
    let t = text.trimmingCharacters(in: .whitespaces)
        .replacingOccurrences(of: "$", with: "")
        .replacingOccurrences(of: ",", with: ".")
    guard let v = Double(t), v.isFinite, v >= 0 else { return nil }
    return v
}
