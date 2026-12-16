import Foundation

/// One GPS fix, free of Core Location so the logic can be unit tested on any platform.
struct GeoPoint: Codable, Equatable {
    var lat: Double
    var lon: Double
    var time: Date
    /// Horizontal accuracy in meters (negative = invalid).
    var accuracy: Double = 10
    /// Speed in meters per second (negative = unknown).
    var speed: Double = -1

    init(lat: Double, lon: Double, time: Date, accuracy: Double = 10, speed: Double = -1) {
        self.lat = lat
        self.lon = lon
        self.time = time
        self.accuracy = accuracy
        self.speed = speed
    }
}

enum Geo {
    static let earthRadius = 6_371_008.8
    static let metersPerMile = 1_609.344

    /// Great-circle distance in meters (haversine).
    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180
        let dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * earthRadius * atan2(sqrt(a), sqrt(max(0, 1 - a)))
    }

    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        distance(a.lat, a.lon, b.lat, b.lon)
    }

    /// Sum of segment lengths in meters.
    static func pathLength(_ points: [GeoPoint]) -> Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for i in 1..<points.count { total += distance(points[i - 1], points[i]) }
        return total
    }

    static func miles(fromMeters m: Double) -> Double { m / metersPerMile }

    /// Point offset from a start by meters north and east (good enough for tests and small distances).
    static func offset(lat: Double, lon: Double, north: Double, east: Double) -> (lat: Double, lon: Double) {
        let dLat = north / earthRadius * 180 / .pi
        let dLon = east / (earthRadius * cos(lat * .pi / 180)) * 180 / .pi
        return (lat + dLat, lon + dLon)
    }

    /// Douglas-Peucker simplification for storage. Keeps both end points.
    /// `tolerance` is in meters, measured on a local flat projection.
    static func simplify(_ points: [GeoPoint], tolerance: Double) -> [GeoPoint] {
        guard points.count > 2 else { return points }
        let lat0 = points[0].lat * .pi / 180
        let xy: [(Double, Double)] = points.map {
            ($0.lon * .pi / 180 * cos(lat0) * earthRadius, $0.lat * .pi / 180 * earthRadius)
        }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let seg = stack.popLast() {
            let s = seg.0, e = seg.1
            guard e > s + 1 else { continue }
            var maxD = 0.0, idx = s
            for i in (s + 1)..<e {
                let d = perpendicular(xy[i], xy[s], xy[e])
                if d > maxD { maxD = d; idx = i }
            }
            if maxD > tolerance {
                keep[idx] = true
                stack.append((s, idx))
                stack.append((idx, e))
            }
        }
        return points.enumerated().filter { keep[$0.offset] }.map { $0.element }
    }

    private static func perpendicular(_ p: (Double, Double), _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let dx = b.0 - a.0, dy = b.1 - a.1
        let len2 = dx * dx + dy * dy
        if len2 == 0 { return hypot(p.0 - a.0, p.1 - a.1) }
        let t = max(0, min(1, ((p.0 - a.0) * dx + (p.1 - a.1) * dy) / len2))
        return hypot(p.0 - (a.0 + t * dx), p.1 - (a.1 + t * dy))
    }

    /// Flat [lat, lon, lat, lon, ...] for the Route model.
    static func flatten(_ points: [GeoPoint]) -> [Double] {
        points.flatMap { [$0.lat, $0.lon] }
    }
}
