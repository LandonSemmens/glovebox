import Foundation
import SwiftData
import MapKit

/// Three weeks of made-up drives around Mobile, Alabama, on real roads (Apple Maps directions),
/// so every screen has something to show. All of them carry `isSample`, so
/// Settings → Remove sample drives takes them out again. Without a connection the
/// routes fall back to a gentle curve between the two places.
@MainActor
enum SampleDrives {
    private struct Spot {
        let name: String
        let lat: Double
        let lon: Double
    }

    private static let home = Spot(name: "Home", lat: 30.7786, lon: -88.2597)
    private static let office = Spot(name: "Office · Dauphin St", lat: 30.6913, lon: -88.0435)
    private static let client = Spot(name: "Harbor Supply Co", lat: 30.8195, lon: -88.0712)
    private static let clinic = Spot(name: "Springhill Clinic", lat: 30.7016, lon: -88.1418)
    private static let airport = Spot(name: "Mobile Airport", lat: 30.6912, lon: -88.2428)
    private static let mall = Spot(name: "Airport Blvd", lat: 30.6779, lon: -88.1264)
    private static let site = Spot(name: "Wilmer Job Site", lat: 30.8216, lon: -88.3612)
    private static let gym = Spot(name: "Gym · Cottage Hill", lat: 30.6501, lon: -88.1527)
    private static let store = Spot(name: "Target · Schillinger", lat: 30.6713, lon: -88.2178)
    private static let bayside = Spot(name: "Daphne Office", lat: 30.6035, lon: -87.9036)

    private struct Trip {
        let from: Spot
        let to: Spot
        let kind: Classification
        let purpose: String
        var client: String = ""
        var via: Spot? = nil
        var expense: (ExpenseKind, Double)? = nil
        var note: String = ""
    }

    private static let week: [[Trip]] = [
        [Trip(from: home, to: office, kind: .personal, purpose: "Commute"),
         Trip(from: office, to: client, kind: .business, purpose: "Customer Visit", client: "Harbor Supply Co", note: "Quarterly order review"),
         Trip(from: client, to: home, kind: .personal, purpose: "Personal")],
        [Trip(from: home, to: site, kind: .business, purpose: "Temporary Site", via: store),
         Trip(from: site, to: home, kind: .business, purpose: "Temporary Site")],
        [Trip(from: home, to: airport, kind: .business, purpose: "Airport/Travel", expense: (.parking, 18)),
         Trip(from: airport, to: mall, kind: .business, purpose: "Meal/Entertain", note: "Lunch with the Gulf Coast team")],
        [Trip(from: home, to: bayside, kind: .business, purpose: "Meeting", expense: (.toll, 2.75)),
         Trip(from: bayside, to: office, kind: .business, purpose: "Between Offices"),
         Trip(from: office, to: gym, kind: .personal, purpose: "Personal")],
        [Trip(from: home, to: clinic, kind: .personal, purpose: "Medical"),
         Trip(from: clinic, to: client, kind: .business, purpose: "Customer Visit", client: "Harbor Supply Co")],
        [Trip(from: home, to: store, kind: .personal, purpose: "Personal"),
         Trip(from: store, to: home, kind: .personal, purpose: "Personal")],
        [Trip(from: home, to: gym, kind: .personal, purpose: "Personal")],
    ]

    /// Loads 21 days of drives. The newest few stay in To sort; two carry a suggestion.
    static func load(_ ctx: ModelContext) async {
        let purposes = (try? ctx.fetch(FetchDescriptor<Purpose>())) ?? []
        let vehicle = (try? ctx.fetch(FetchDescriptor<Vehicle>()))?.first { $0.isDefault }
            ?? (try? ctx.fetch(FetchDescriptor<Vehicle>()))?.first
        let calendar = Calendar.current
        var routes: [String: [CLLocationCoordinate2D]] = [:]
        var made = 0

        for day in 0..<21 {
            guard let date = calendar.date(byAdding: .day, value: -day, to: .now) else { continue }
            let trips = week[day % week.count]
            var hour = 7.5 + Double(day % 3) * 0.5
            for (i, trip) in trips.enumerated() {
                guard let start = calendar.date(bySettingHour: Int(hour), minute: Int((hour - floor(hour)) * 60) + (day * 7) % 20,
                                                second: 0, of: date), start < .now.addingTimeInterval(-3600) else { continue }
                var line = await road(trip.from, trip.via ?? trip.to, cache: &routes)
                var pauseAt: Int? = nil
                if let via = trip.via {
                    let p = line.count - 1
                    pauseAt = p
                    line += await road(via, trip.to, cache: &routes).dropFirst()
                    // Sit at the stop: the same spot twice, the second one later, so the stop shows.
                    line.insert(line[p], at: p + 1)
                }
                let meters = length(line)
                let miles = (meters / 1609.344 * 10).rounded() / 10
                let driving = meters / 15.6 // about 35 mph on average
                let pause: TimeInterval = pauseAt == nil ? 0 : 14 * 60
                let end = start.addingTimeInterval(driving + pause)

                let d = Drive(startDate: start, endDate: end, startName: trip.from.name, endName: trip.to.name, miles: miles)
                d.isSample = true
                d.vehicle = vehicle
                d.notes = trip.note
                d.route = Route(coordinates: line.flatMap { [$0.latitude, $0.longitude] },
                                times: times(line, start: start, driving: driving, pauseAt: pauseAt, pause: pause))
                let recent = day == 0 || (day == 1 && i > 0)
                if recent {
                    if !trip.client.isEmpty || trip.purpose == "Commute" {
                        d.suggestedClassificationRaw = trip.kind.rawValue
                        d.suggestedPurposeName = trip.purpose
                        d.suggestedClientName = trip.client
                        d.suggestionReason = "You've driven to \(trip.to.name) 6 times, all \(trip.kind.label.lowercased())"
                        d.suggestionConfidence = 0.9
                    }
                } else {
                    d.classification = trip.kind
                    d.purpose = purposes.first { $0.name == trip.purpose && $0.classification == trip.kind }
                        ?? purposes.first { $0.name == (trip.kind == .business ? "Business" : "Personal") }
                    if !trip.client.isEmpty { d.client = Store.client(named: trip.client, in: ctx) }
                    // Two days back, the rules sorted these on their own ("Sorted for you").
                    if day == 2 {
                        d.autoSorted = true
                        d.suggestionReason = "Named place: \(trip.to.name)"
                        d.suggestionConfidence = 0.95
                    }
                }
                ctx.insert(d)
                if let cost = trip.expense {
                    let e = Expense(kind: cost.0, amount: cost.1, date: end)
                    ctx.insert(e)
                    e.drive = d
                }
                made += 1
                hour += Double(driving + pause) / 3600 + 2.5 + Double((day + i) % 3)
            }
        }
        try? ctx.save()
        WidgetSync.refresh(ctx)
        DebugLog.shared.add("Loaded \(made) sample drives")
    }

    /// The driving route between two places, asked of Apple Maps once per pair.
    private static func road(_ a: Spot, _ b: Spot, cache: inout [String: [CLLocationCoordinate2D]]) async -> [CLLocationCoordinate2D] {
        let key = "\(a.name)>\(b.name)"
        if let hit = cache[key] { return hit }
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: a.lat, longitude: a.lon)))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: b.lat, longitude: b.lon)))
        req.transportType = .automobile
        var line: [CLLocationCoordinate2D]
        if let route = try? await MKDirections(request: req).calculate().routes.first {
            let poly = route.polyline
            let pts = poly.points()
            line = (0..<poly.pointCount).map { pts[$0].coordinate }
            if line.count > 260 {
                let step = Double(line.count - 1) / 259
                line = (0..<260).map { line[Int((Double($0) * step).rounded())] }
            }
        } else {
            line = curve(a, b)
        }
        cache[key] = line
        return line
    }

    /// A soft arc between two places, for when directions aren't available.
    private static func curve(_ a: Spot, _ b: Spot) -> [CLLocationCoordinate2D] {
        let n = 40
        let dLat = b.lat - a.lat, dLon = b.lon - a.lon
        return (0...n).map { i in
            let t = Double(i) / Double(n)
            let bow = sin(t * .pi) * 0.12
            return CLLocationCoordinate2D(latitude: a.lat + dLat * t - dLon * bow,
                                          longitude: a.lon + dLon * t + dLat * bow)
        }
    }

    private static func length(_ line: [CLLocationCoordinate2D]) -> Double {
        zip(line, line.dropFirst()).reduce(0) {
            $0 + CLLocation(latitude: $1.0.latitude, longitude: $1.0.longitude)
                .distance(from: CLLocation(latitude: $1.1.latitude, longitude: $1.1.longitude))
        }
    }

    /// One time per point, spread by distance, with the stop's wait added at `pauseAt`.
    private static func times(_ line: [CLLocationCoordinate2D], start: Date, driving: TimeInterval,
                              pauseAt: Int?, pause: TimeInterval) -> [Double] {
        let total = max(length(line), 1)
        var out: [Double] = []
        var run = 0.0
        for (i, c) in line.enumerated() {
            if i > 0 {
                run += CLLocation(latitude: line[i - 1].latitude, longitude: line[i - 1].longitude)
                    .distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            }
            var t = start.timeIntervalSince1970 + driving * run / total
            if let p = pauseAt, i > p { t += pause }
            out.append(t)
        }
        return out
    }
}
