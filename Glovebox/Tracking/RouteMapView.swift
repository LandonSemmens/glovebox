import SwiftUI
import MapKit
import UIKit

/// A real Apple Maps snapshot of a drive's route (dark map, route drawn on top).
struct RouteMapView: View {
    let coordinates: [Double]
    var height: CGFloat = 120
    var label = "Route map"
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.card
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    Image(systemName: "map").foregroundStyle(Color.unsortedGrey)
                }
            }
            .task(id: "\(Int(geo.size.width))x\(Int(geo.size.height))-\(RouteSnapshots.key(coordinates))") {
                image = await RouteSnapshots.image(coordinates, size: geo.size)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }
}

@MainActor
enum RouteSnapshots {
    private static let memory = NSCache<NSString, UIImage>()

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("route-maps", isDirectory: true)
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

    static func image(_ c: [Double], size: CGSize) async -> UIImage? {
        guard c.count >= 4, size.width > 10, size.height > 10 else { return nil }
        let name = "\(key(c))-\(Int(size.width))x\(Int(size.height))"
        if let img = memory.object(forKey: name as NSString) { return img }
        let file = folder.appendingPathComponent(name + ".png")
        if let data = try? Data(contentsOf: file), let img = UIImage(data: data) {
            memory.setObject(img, forKey: name as NSString)
            return img
        }

        let coords = stride(from: 0, to: c.count - 1, by: 2).map {
            CLLocationCoordinate2D(latitude: c[$0], longitude: c[$0 + 1])
        }
        let options = MKMapSnapshotter.Options()
        options.mapRect = fittedRect(coords, aspect: size.width / size.height)
        options.size = size
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        options.pointOfInterestFilter = .excludingAll
        guard let shot = try? await MKMapSnapshotter(options: options).start() else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = shot.image.scale
        let img = UIGraphicsImageRenderer(size: shot.image.size, format: format).image { _ in
            shot.image.draw(at: .zero)
            let path = UIBezierPath()
            for (i, coord) in coords.enumerated() {
                let p = shot.point(for: coord)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.lineWidth = 4
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            UIColor(red: 0x2F / 255, green: 0xAE / 255, blue: 0x7C / 255, alpha: 1).setStroke()
            path.stroke()
            dot(at: shot.point(for: coords[0]), fill: .white)
            dot(at: shot.point(for: coords[coords.count - 1]), fill: UIColor(red: 0xF2 / 255, green: 0xC2 / 255, blue: 0x30 / 255, alpha: 1))
        }
        memory.setObject(img, forKey: name as NSString)
        if let png = img.pngData() { try? png.write(to: file, options: .atomic) }
        return img
    }

    private static func dot(at p: CGPoint, fill: UIColor) {
        let r: CGFloat = 5
        let circle = UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        fill.setFill()
        circle.fill()
        UIColor(red: 0x17 / 255, green: 0x19 / 255, blue: 0x1C / 255, alpha: 1).setStroke()
        circle.lineWidth = 2
        circle.stroke()
    }

    /// Bounding box of the route, padded and widened to the snapshot's shape.
    private static func fittedRect(_ coords: [CLLocationCoordinate2D], aspect: CGFloat) -> MKMapRect {
        var rect = MKPolyline(coordinates: coords, count: coords.count).boundingMapRect
        let minSide = 400 * MKMapPointsPerMeterAtLatitude(coords[0].latitude) // at least ~400 m across
        let w = max(rect.size.width, minSide), h = max(rect.size.height, minSide)
        rect = MKMapRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
        rect = rect.insetBy(dx: -w * 0.15, dy: -h * 0.2)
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
