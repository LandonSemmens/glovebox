import SwiftUI
import MapKit
import UIKit

/// A real Apple Maps picture of a drive (muted dark map), with the route drawn on top by SwiftUI
/// so it can draw itself in: white line with a dark casing, a green ring where the drive started
/// and a lane-yellow dot where it ended. The draw-in plays once per drive per launch.
struct RouteMapView: View {
    let coordinates: [Double]
    var height: CGFloat = 120
    var cornerRadius: CGFloat = 14
    var label = "Route map"
    var animated = true

    @State private var shot: RouteShot?
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var key: String { RouteSnapshots.key(coordinates) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                GB.mapLand
                if let shot {
                    Image(uiImage: shot.image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .transition(.opacity)
                    RouteLine(points: shot.points, progress: progress)
                }
            }
            .task(id: "\(Int(geo.size.width))x\(Int(geo.size.height))-\(key)") {
                guard let made = await RouteSnapshots.shot(coordinates, size: geo.size) else { return }
                let firstTime = animated && !reduceMotion && RouteSnapshots.markDrawn(key)
                withAnimation(GBMotion.fade) { shot = made }
                if firstTime {
                    progress = 0
                    withAnimation(GBMotion.draw.delay(0.1)) { progress = 1 }
                } else {
                    progress = 1
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }
}

/// The route over a snapshot, in unit coordinates (0...1 across the picture).
struct RouteLine: View {
    let points: [CGPoint]
    var progress: CGFloat = 1
    var width: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let path = RoutePath(points: points)
            ZStack {
                path.trim(from: 0, to: progress)
                    .stroke(Color(hex: 0x0A0C0D), style: StrokeStyle(lineWidth: width + 3, lineCap: .round, lineJoin: .round))
                path.trim(from: 0, to: progress)
                    .stroke(GB.paper, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                if let first = points.first {
                    Circle()
                        .fill(GB.asphalt)
                        .overlay(Circle().stroke(GB.greenInk, lineWidth: 3))
                        .frame(width: 12, height: 12)
                        .position(x: first.x * size.width, y: first.y * size.height)
                }
                if let last = points.last {
                    Circle()
                        .fill(GB.yellow)
                        .overlay(Circle().stroke(GB.asphalt, lineWidth: 2))
                        .frame(width: 13, height: 13)
                        .position(x: last.x * size.width, y: last.y * size.height)
                        .scaleEffect(progress > 0.98 ? 1 : 0.01, anchor: UnitPoint(x: last.x, y: last.y))
                        .opacity(progress > 0.98 ? 1 : 0)
                        .animation(GBMotion.tap, value: progress > 0.98)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Polyline through unit points, scaled to the rect it is drawn in.
struct RoutePath: Shape {
    let points: [CGPoint]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for (i, pt) in points.enumerated() {
            let q = CGPoint(x: rect.minX + pt.x * rect.width, y: rect.minY + pt.y * rect.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }
}

/// A map picture and where the route falls on it.
final class RouteShot {
    let image: UIImage
    let points: [CGPoint]
    init(image: UIImage, points: [CGPoint]) {
        self.image = image
        self.points = points
    }
}

@MainActor
enum RouteSnapshots {
    private static let memory = NSCache<NSString, RouteShot>()
    private static var drawn = Set<String>()

    /// True the first time a route is shown this launch (it then draws in); false after.
    static func markDrawn(_ key: String) -> Bool { drawn.insert(key).inserted }

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("route-maps-v2", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated static func key(_ c: [Double]) -> String {
        guard c.count >= 4 else { return "none" }
        // FNV-1a over the coordinates: stable across launches, unlike hashValue.
        var h: UInt64 = 0xcbf29ce484222325
        for v in c {
            var bits = v.bitPattern
            for _ in 0..<8 {
                h ^= bits & 0xff
                h = h &* 0x100000001b3
                bits >>= 8
            }
        }
        return String(h, radix: 16)
    }

    static func shot(_ c: [Double], size: CGSize) async -> RouteShot? {
        guard c.count >= 4, size.width > 10, size.height > 10 else { return nil }
        let name = "\(key(c))-\(Int(size.width))x\(Int(size.height))"
        if let hit = memory.object(forKey: name as NSString) { return hit }
        let png = folder.appendingPathComponent(name + ".png")
        let json = folder.appendingPathComponent(name + ".json")
        if let data = try? Data(contentsOf: png), let img = UIImage(data: data),
           let raw = try? Data(contentsOf: json), let flat = try? JSONDecoder().decode([Double].self, from: raw) {
            let made = RouteShot(image: img, points: unpack(flat))
            memory.setObject(made, forKey: name as NSString)
            return made
        }

        let coords = stride(from: 0, to: c.count - 1, by: 2).map {
            CLLocationCoordinate2D(latitude: c[$0], longitude: c[$0 + 1])
        }
        let options = MKMapSnapshotter.Options()
        options.mapRect = fittedRect(coords, aspect: size.width / size.height)
        options.size = size
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = config
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }

        let thinned = thin(coords, max: 400)
        let unit = thinned.map { co -> CGPoint in
            let p = snapshot.point(for: co)
            return CGPoint(x: p.x / size.width, y: p.y / size.height)
        }
        let made = RouteShot(image: snapshot.image, points: unit)
        memory.setObject(made, forKey: name as NSString)
        if let data = snapshot.image.pngData() { try? data.write(to: png, options: .atomic) }
        if let data = try? JSONEncoder().encode(unit.flatMap { [Double($0.x), Double($0.y)] }) {
            try? data.write(to: json, options: .atomic)
        }
        return made
    }

    private static func unpack(_ flat: [Double]) -> [CGPoint] {
        stride(from: 0, to: flat.count - 1, by: 2).map { CGPoint(x: flat[$0], y: flat[$0 + 1]) }
    }

    /// Keeps every nth point so long drives stay cheap to draw; always keeps both ends.
    private static func thin(_ c: [CLLocationCoordinate2D], max: Int) -> [CLLocationCoordinate2D] {
        guard c.count > max, let last = c.last else { return c }
        let step = Int((Double(c.count) / Double(max)).rounded(.up))
        var out = stride(from: 0, to: c.count, by: step).map { c[$0] }
        out.append(last)
        return out
    }

    /// Bounding box of the route, padded and widened to the snapshot's shape.
    static func fittedRect(_ coords: [CLLocationCoordinate2D], aspect: CGFloat) -> MKMapRect {
        var rect = MKPolyline(coordinates: coords, count: coords.count).boundingMapRect
        let minSide = 400 * MKMapPointsPerMeterAtLatitude(coords[0].latitude) // at least ~400 m across
        let w = max(rect.size.width, minSide), h = max(rect.size.height, minSide)
        rect = MKMapRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
        rect = rect.insetBy(dx: -w * 0.15, dy: -h * 0.22)
        let a = Double(aspect)
        if rect.size.width / rect.size.height < a {
            let nw = rect.size.height * a
            rect = MKMapRect(x: rect.midX - nw / 2, y: rect.origin.y, width: nw, height: rect.size.height)
        } else {
            let nh = rect.size.width / a
            rect = MKMapRect(x: rect.origin.x, y: rect.midY - nh / 2, width: rect.size.width, height: nh)
        }
        return rect
    }
}
