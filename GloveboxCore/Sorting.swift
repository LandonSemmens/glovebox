import Foundation

// Pure logic behind auto-sorting (Phase 6): work hours, named places, frequent routes,
// calendar matches and the ranking that picks one suggestion. No SwiftData, no EventKit,
// no Core Location, so `swift test` covers it in CI. The app (Glovebox/Sorting) gathers the
// facts, calls `SortEngine`, and writes the answer onto the drive.

// MARK: - Work hours

/// The hours and days a person works. Drives that start inside them suggest Business.
struct WorkSchedule: Equatable, Codable {
    var enabled = false
    /// Bit (weekday - 1) is set when that weekday is a work day. Calendar weekdays: 1 = Sunday ... 7 = Saturday.
    var daysMask = WorkSchedule.mondayToFriday
    /// Minutes after midnight.
    var startMinute = 9 * 60
    var endMinute = 17 * 60
    /// Also suggest Personal for drives outside the hours.
    var personalOutside = false

    static let mondayToFriday = 0b0111110

    init(enabled: Bool = false, daysMask: Int = WorkSchedule.mondayToFriday,
         startMinute: Int = 9 * 60, endMinute: Int = 17 * 60, personalOutside: Bool = false) {
        self.enabled = enabled
        self.daysMask = daysMask
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.personalOutside = personalOutside
    }

    func isWorkDay(_ weekday: Int) -> Bool {
        guard (1...7).contains(weekday) else { return false }
        return daysMask & (1 << (weekday - 1)) != 0
    }

    static func setting(_ weekday: Int, on: Bool, in mask: Int) -> Int {
        guard (1...7).contains(weekday) else { return mask }
        return on ? mask | (1 << (weekday - 1)) : mask & ~(1 << (weekday - 1))
    }

    /// True when `date` falls on a work day between the start and end time. A window that
    /// ends before it starts (night shift) runs past midnight; the weekday is the start day.
    func isWorkTime(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let weekday = c.weekday ?? 1
        if startMinute <= endMinute {
            return isWorkDay(weekday) && minute >= startMinute && minute < endMinute
        }
        if minute >= startMinute { return isWorkDay(weekday) }
        if minute < endMinute {
            // The small hours belong to the shift that began the evening before.
            return isWorkDay(weekday == 1 ? 7 : weekday - 1)
        }
        return false
    }

    /// "9:00 AM to 5:00 PM, Mon to Fri"
    func summary() -> String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let days = (1...7).filter { isWorkDay($0) }.map { names[$0 - 1] }
        func t(_ m: Int) -> String {
            let h = m / 60, mm = m % 60
            let h12 = h % 12 == 0 ? 12 : h % 12
            return "\(h12):\(zeroPad(mm, 2)) \(h < 12 ? "AM" : "PM")"
        }
        return "\(t(startMinute)) to \(t(endMinute)), \(days.isEmpty ? "no days" : days.joined(separator: " "))"
    }
}

// MARK: - Facts about a drive

/// Where a drive started and ended. Coordinates are missing for hand-entered drives;
/// those fall back to matching on the place names.
struct Endpoints: Equatable {
    var startLat: Double?
    var startLon: Double?
    var endLat: Double?
    var endLon: Double?
    var startName: String = ""
    var endName: String = ""

    init(startLat: Double? = nil, startLon: Double? = nil, endLat: Double? = nil, endLon: Double? = nil,
         startName: String = "", endName: String = "") {
        self.startLat = startLat
        self.startLon = startLon
        self.endLat = endLat
        self.endLon = endLon
        self.startName = startName
        self.endName = endName
    }

    /// The first and last point of a flat [lat, lon, lat, lon, ...] route, if it has two points.
    init(route: [Double], startName: String = "", endName: String = "") {
        if route.count >= 4 {
            self.init(startLat: route[0], startLon: route[1], endLat: route[route.count - 2], endLon: route[route.count - 1],
                      startName: startName, endName: endName)
        } else {
            self.init(startName: startName, endName: endName)
        }
    }
}

/// What the engine needs to know about the drive being sorted.
struct DriveFacts: Equatable {
    var endpoints: Endpoints
    var start: Date
    var end: Date
}

// MARK: - Candidates and the winning suggestion

enum SortSource: Int, Equatable, Comparable {
    /// Lower raw value wins a tie.
    case place = 0, calendar, route, workHours
    static func < (a: SortSource, b: SortSource) -> Bool { a.rawValue < b.rawValue }
}

/// One rule's opinion about a drive.
struct SortCandidate: Equatable {
    var source: SortSource
    var kind: LogKind           // .business or .personal
    var purpose: String         // "" = the plain Business / Personal purpose
    var client: String          // "" = none
    var confidence: Double      // 0...1
    var reason: String          // "Frequent route", "Calendar: Smith", ...
}

/// The answer shown on a drive: purpose pre-filled, labeled with why.
struct SortSuggestion: Equatable {
    var kind: LogKind
    var purpose: String
    var client: String
    var reason: String
    var confidence: Double
    var source: SortSource
    /// A strong rule that says the opposite exists, so a person should look.
    var conflict: Bool
    /// High enough that the "auto-sort" setting may apply it without a tap.
    var autoSortable: Bool
}

enum SortConfidence {
    /// Rules at or above this may sort a drive on their own when the person allows it.
    static let autoThreshold = 0.8
    /// Below this a candidate is not worth showing.
    static let minimum = 0.4
    static let placeDefault = 0.95
    static let placeStartOnly = 0.85
    static let calendarWithClient = 0.9
    static let calendarArrival = 0.75
    static let calendarDeparture = 0.7
    static let workHours = 0.5
    static let outsideWorkHours = 0.4

    /// Confidence for a repeat route: more matching drives, more trust; a split history less.
    static func route(count: Int, share: Double) -> Double {
        let base: Double
        switch count {
        case ..<2: return 0
        case 2: base = 0.7
        case 3: base = 0.8
        default: base = 0.88
        }
        return base * share
    }
}

// MARK: - Named places

/// A named location with a radius, e.g. "Office", 150 m. `kind` .unsorted means no default purpose.
struct NamedSpot: Equatable {
    var id: Int
    var name: String
    var lat: Double
    var lon: Double
    var radius: Double
    var kind: LogKind = .unsorted
    var purpose: String = ""
    var client: String = ""
}

enum PlaceMatcher {
    static let defaultRadius = 150.0

    /// The spot whose circle holds the point. When circles overlap, the one the point is
    /// deepest inside (smallest distance relative to radius) wins.
    static func match(lat: Double, lon: Double, in spots: [NamedSpot]) -> NamedSpot? {
        var best: (NamedSpot, Double)?
        for s in spots where s.radius > 0 {
            let d = Geo.distance(lat, lon, s.lat, s.lon)
            guard d <= s.radius else { continue }
            let ratio = d / s.radius
            if best == nil || ratio < best!.1 { best = (s, ratio) }
        }
        return best?.0
    }

    /// Candidates from the places a drive starts and ends at. Only places with a default
    /// purpose speak; a plain named place just renames the drive's end.
    static func candidates(for e: Endpoints, spots: [NamedSpot]) -> [SortCandidate] {
        var out: [SortCandidate] = []
        if let la = e.endLat, let lo = e.endLon, let s = match(lat: la, lon: lo, in: spots), s.kind != .unsorted {
            out.append(SortCandidate(source: .place, kind: s.kind, purpose: s.purpose, client: s.client,
                                     confidence: SortConfidence.placeDefault, reason: "Place: \(s.name)"))
        }
        if let la = e.startLat, let lo = e.startLon, let s = match(lat: la, lon: lo, in: spots), s.kind != .unsorted {
            out.append(SortCandidate(source: .place, kind: s.kind, purpose: s.purpose, client: s.client,
                                     confidence: SortConfidence.placeStartOnly, reason: "Place: \(s.name)"))
        }
        return out
    }
}

// MARK: - Frequent routes

/// A drive the person already sorted.
struct HistoryDrive: Equatable {
    var endpoints: Endpoints
    var kind: LogKind
    var purpose: String = ""
    var client: String = ""
    var miles: Double = 0
}

enum RouteMatcher {
    static let defaultRadius = 250.0
    static let minimumMatches = 2
    /// The history must lean this far one way (business vs personal) to suggest anything.
    static let minimumShare = 0.6

    private static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Two ends are the same place when both have coordinates within `radius`; without
    /// coordinates on both sides, when the names match.
    static func sameSpot(_ lat1: Double?, _ lon1: Double?, _ name1: String,
                         _ lat2: Double?, _ lon2: Double?, _ name2: String, radius: Double) -> Bool {
        if let a = lat1, let b = lon1, let c = lat2, let d = lon2 {
            return Geo.distance(a, b, c, d) <= radius
        }
        let n1 = clean(name1), n2 = clean(name2)
        return !n1.isEmpty && n1 == n2
    }

    /// Same start and end, or the same two places the other way round.
    static func sameRoute(_ a: Endpoints, _ b: Endpoints, radius: Double = defaultRadius) -> Bool {
        func s(_ x: Endpoints, _ y: Endpoints, startToStart: Bool) -> Bool {
            if startToStart {
                return sameSpot(x.startLat, x.startLon, x.startName, y.startLat, y.startLon, y.startName, radius: radius)
                    && sameSpot(x.endLat, x.endLon, x.endName, y.endLat, y.endLon, y.endName, radius: radius)
            }
            return sameSpot(x.startLat, x.startLon, x.startName, y.endLat, y.endLon, y.endName, radius: radius)
                && sameSpot(x.endLat, x.endLon, x.endName, y.startLat, y.startLon, y.startName, radius: radius)
        }
        return s(a, b, startToStart: true) || s(a, b, startToStart: false)
    }

    /// Most common non-empty value; ties go to the one seen first (history is newest first).
    private static func mostCommon(_ values: [String]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for v in values where !v.isEmpty {
            if counts[v] == nil { order.append(v) }
            counts[v, default: 0] += 1
        }
        var best = "", bestCount = 0
        for v in order where counts[v]! > bestCount { best = v; bestCount = counts[v]! }
        return best
    }

    /// What earlier drives on the same route say. History is newest first.
    static func candidate(for e: Endpoints, history: [HistoryDrive], radius: Double = defaultRadius) -> SortCandidate? {
        let same = history.filter { ($0.kind == .business || $0.kind == .personal) && sameRoute(e, $0.endpoints, radius: radius) }
        let business = same.filter { $0.kind == .business }
        let personal = same.filter { $0.kind == .personal }
        guard business.count + personal.count >= minimumMatches else { return nil }
        let winners = business.count >= personal.count ? business : personal
        let kind: LogKind = business.count >= personal.count ? .business : .personal
        let share = Double(winners.count) / Double(same.count)
        guard share >= minimumShare else { return nil }
        let conf = SortConfidence.route(count: winners.count, share: share)
        guard conf >= SortConfidence.minimum else { return nil }
        return SortCandidate(source: .route, kind: kind, purpose: mostCommon(winners.map(\.purpose)),
                             client: mostCommon(winners.map(\.client)), confidence: conf, reason: "Frequent route")
    }
}

/// A route driven again and again, for the Frequent drives list.
struct RouteCluster: Equatable {
    var startName: String
    var endName: String
    var count: Int
    var business: Int
    var personal: Int
    var miles: Double
    var purpose: String

    var dominantKind: LogKind { business == personal ? .unsorted : (business > personal ? .business : .personal) }
}

enum RouteClusterer {
    /// Groups drives that share a route (either direction). Newest-first history keeps the
    /// names from the most recent drive. Routes driven at least `minimum` times, most first.
    static func clusters(from history: [HistoryDrive], radius: Double = RouteMatcher.defaultRadius,
                         minimum: Int = 2) -> [RouteCluster] {
        struct Group { var rep: Endpoints; var members: [HistoryDrive] }
        var groups: [Group] = []
        for h in history {
            if let i = groups.firstIndex(where: { RouteMatcher.sameRoute($0.rep, h.endpoints, radius: radius) }) {
                groups[i].members.append(h)
            } else {
                groups.append(Group(rep: h.endpoints, members: [h]))
            }
        }
        return groups
            .filter { $0.members.count >= minimum }
            .map { g in
                let b = g.members.filter { $0.kind == .business }
                let p = g.members.filter { $0.kind == .personal }
                let top = b.count >= p.count ? b : p
                var counts: [String: Int] = [:]
                for m in top where !m.purpose.isEmpty { counts[m.purpose, default: 0] += 1 }
                let purpose = counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key ?? ""
                return RouteCluster(startName: g.rep.startName, endName: g.rep.endName, count: g.members.count,
                                    business: b.count, personal: p.count,
                                    miles: g.members.map(\.miles).reduce(0, +) / Double(g.members.count), purpose: purpose)
            }
            .sorted { $0.count != $1.count ? $0.count > $1.count : ($0.startName + $0.endName) < ($1.startName + $1.endName) }
    }
}

// MARK: - Calendar match

/// A calendar event reduced to what matching needs. The app fills the coordinates by
/// geocoding the event's address.
struct CalendarEvent: Equatable {
    var title: String
    var start: Date
    var end: Date
    var lat: Double?
    var lon: Double?
    var isAllDay: Bool = false
}

enum CalendarMatcher {
    static let nearMeters = 400.0
    /// A drive may end up to this long before the event starts.
    static let arriveEarly: TimeInterval = 90 * 60
    /// A drive may leave up to this long after the event ends (or just before it ends).
    static let leaveLate: TimeInterval = 60 * 60
    static let leaveEarly: TimeInterval = 15 * 60

    /// A client whose name appears in the title ("Meet Smith & Co" -> "Smith & Co"). Longest name wins.
    static func clientName(in title: String, clients: [String]) -> String {
        let t = title.lowercased()
        let sorted = clients.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.sorted { $0.count > $1.count }
        return sorted.first { t.contains($0.lowercased()) } ?? ""
    }

    static func shortTitle(_ title: String, limit: Int = 24) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "event" }
        return t.count <= limit ? t : String(t.prefix(limit - 1)) + "…"
    }

    /// The best event for a drive: one that happens where the drive ended (arriving shortly
    /// before or during it) or where it started (leaving right after it).
    static func candidate(for facts: DriveFacts, events: [CalendarEvent], clients: [String],
                          radius: Double = nearMeters) -> SortCandidate? {
        struct Hit { var event: CalendarEvent; var arrival: Bool; var gap: TimeInterval }
        var hits: [Hit] = []
        for ev in events where !ev.isAllDay {
            guard let la = ev.lat, let lo = ev.lon else { continue }
            if let a = facts.endpoints.endLat, let b = facts.endpoints.endLon,
               Geo.distance(a, b, la, lo) <= radius,
               facts.end >= ev.start.addingTimeInterval(-arriveEarly), facts.end <= ev.end {
                hits.append(Hit(event: ev, arrival: true, gap: abs(facts.end.timeIntervalSince(ev.start))))
            } else if let a = facts.endpoints.startLat, let b = facts.endpoints.startLon,
                      Geo.distance(a, b, la, lo) <= radius,
                      facts.start >= ev.end.addingTimeInterval(-leaveEarly), facts.start <= ev.end.addingTimeInterval(leaveLate) {
                hits.append(Hit(event: ev, arrival: false, gap: abs(facts.start.timeIntervalSince(ev.end))))
            }
        }
        // Arrivals before departures, then the closest in time.
        guard let best = hits.min(by: { $0.arrival != $1.arrival ? $0.arrival : $0.gap < $1.gap }) else { return nil }
        let client = clientName(in: best.event.title, clients: clients)
        let conf = !client.isEmpty ? SortConfidence.calendarWithClient
            : (best.arrival ? SortConfidence.calendarArrival : SortConfidence.calendarDeparture)
        return SortCandidate(source: .calendar, kind: .business, purpose: client.isEmpty ? "Meeting" : "Customer Visit",
                             client: client, confidence: conf,
                             reason: "Calendar: \(client.isEmpty ? shortTitle(best.event.title) : client)")
    }
}

// MARK: - Putting it together

/// Everything the rules look at besides the drive itself.
struct SortContext {
    var spots: [NamedSpot] = []
    var history: [HistoryDrive] = []
    var events: [CalendarEvent] = []
    var clientNames: [String] = []
    var schedule = WorkSchedule()
    var useRoutes = true
    var autoThreshold = SortConfidence.autoThreshold
}

enum SortEngine {
    static func candidates(for facts: DriveFacts, _ ctx: SortContext, calendar: Calendar = .current) -> [SortCandidate] {
        var out = PlaceMatcher.candidates(for: facts.endpoints, spots: ctx.spots)
        if let c = CalendarMatcher.candidate(for: facts, events: ctx.events, clients: ctx.clientNames) { out.append(c) }
        if ctx.useRoutes, let c = RouteMatcher.candidate(for: facts.endpoints, history: ctx.history) { out.append(c) }
        if ctx.schedule.enabled {
            if ctx.schedule.isWorkTime(facts.start, calendar: calendar) {
                out.append(SortCandidate(source: .workHours, kind: .business, purpose: "", client: "",
                                         confidence: SortConfidence.workHours, reason: "Work hours"))
            } else if ctx.schedule.personalOutside {
                out.append(SortCandidate(source: .workHours, kind: .personal, purpose: "", client: "",
                                         confidence: SortConfidence.outsideWorkHours, reason: "Outside work hours"))
            }
        }
        return out.filter { $0.confidence >= SortConfidence.minimum }
    }

    /// The single best suggestion: highest confidence, ties to the stronger kind of rule.
    /// A client is borrowed from another rule that agrees on business/personal.
    static func suggest(for facts: DriveFacts, _ ctx: SortContext, calendar: Calendar = .current) -> SortSuggestion? {
        let all = candidates(for: facts, ctx, calendar: calendar)
        let ranked = all.sorted {
            $0.confidence != $1.confidence ? $0.confidence > $1.confidence : $0.source < $1.source
        }
        guard let top = ranked.first else { return nil }
        let agreeing = ranked.filter { $0.kind == top.kind }
        let client = top.client.isEmpty ? (agreeing.first { !$0.client.isEmpty }?.client ?? "") : top.client
        let purpose = top.purpose.isEmpty ? (agreeing.first { !$0.purpose.isEmpty && $0.confidence >= ctx.autoThreshold }?.purpose ?? "") : top.purpose
        let conflict = ranked.contains { $0.kind != top.kind && $0.confidence >= ctx.autoThreshold }
        return SortSuggestion(kind: top.kind, purpose: purpose, client: client, reason: top.reason,
                              confidence: top.confidence, source: top.source, conflict: conflict,
                              autoSortable: top.confidence >= ctx.autoThreshold && !conflict)
    }
}

// MARK: - Per-client totals

struct ClientSubtotal: Equatable {
    var name: String
    var drives = 0
    var milesTenths = 0
    var valueCents = 0
}

enum ClientTotals {
    static let none = "No client"

    /// Drives, miles and value per client, biggest first. Empty when no drive has a client,
    /// so reports without clients look exactly as before. Drives with no client are grouped last.
    static func build(rows: [ReportRow]) -> [ClientSubtotal] {
        guard rows.contains(where: { !$0.client.isEmpty }) else { return [] }
        var map: [String: ClientSubtotal] = [:]
        for r in rows {
            let key = r.client.isEmpty ? none : r.client
            var s = map[key] ?? ClientSubtotal(name: key)
            s.drives += 1
            s.milesTenths += r.milesTenths
            s.valueCents += r.valueCents
            map[key] = s
        }
        return map.values.sorted {
            if ($0.name == none) != ($1.name == none) { return $1.name == none }
            return $0.milesTenths != $1.milesTenths ? $0.milesTenths > $1.milesTenths : $0.name < $1.name
        }
    }
}
