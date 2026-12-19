import UIKit

/// The last drive's map picture for the widgets. The app draws it with MapKit (widgets can't)
/// and saves it in the App Group with the route's position on it; widgets read it back.
enum WidgetMapStore {
    struct Meta: Codable {
        var driveStart: Date
        /// Unit x, y pairs: where the route runs on the picture.
        var points: [Double]
    }

    struct Map {
        let image: UIImage
        let points: [CGPoint]
    }

    /// Square, in points; widgets show it at about this size.
    static let size = CGSize(width: 240, height: 240)

    private static var imageURL: URL? { AppGroup.containerURL?.appendingPathComponent("widget-last-map.png") }
    private static var metaURL: URL? { AppGroup.containerURL?.appendingPathComponent("widget-last-map.json") }

    static func write(png: Data, points: [CGPoint], driveStart: Date) {
        guard let imageURL, let metaURL else { return }
        let meta = Meta(driveStart: driveStart, points: points.flatMap { [Double($0.x), Double($0.y)] })
        guard let json = try? JSONEncoder().encode(meta) else { return }
        try? png.write(to: imageURL, options: .atomic)
        try? json.write(to: metaURL, options: .atomic)
    }

    /// The saved map, if it belongs to the drive that started at `driveStart`.
    static func read(for driveStart: Date) -> Map? {
        guard let imageURL, let metaURL,
              let raw = try? Data(contentsOf: metaURL),
              let meta = try? JSONDecoder().decode(Meta.self, from: raw),
              abs(meta.driveStart.timeIntervalSince(driveStart)) < 1,
              let image = UIImage(contentsOfFile: imageURL.path) else { return nil }
        var pts: [CGPoint] = []
        var i = 0
        while i + 1 < meta.points.count {
            pts.append(CGPoint(x: meta.points[i], y: meta.points[i + 1]))
            i += 2
        }
        return Map(image: image, points: pts)
    }

    static func savedDriveStart() -> Date? {
        guard let metaURL, let raw = try? Data(contentsOf: metaURL),
              let meta = try? JSONDecoder().decode(Meta.self, from: raw) else { return nil }
        return meta.driveStart
    }
}
