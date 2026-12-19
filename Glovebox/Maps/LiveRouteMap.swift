import SwiftUI
import MapKit

/// A real map of the drive being recorded. The route grows with every GPS fix and the camera
/// glides along behind the car; the start keeps its green ring.
struct LiveRouteMap: View {
    let points: [GeoPoint]
    var interactive = false
    /// Meters from the car to the edge of the view, roughly.
    var distance: CLLocationDistance = 1600
    @Binding var following: Bool

    @State private var camera: MapCameraPosition = .automatic
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(points: [GeoPoint], interactive: Bool = false, distance: CLLocationDistance = 1600,
         following: Binding<Bool> = .constant(true)) {
        self.points = points
        self.interactive = interactive
        self.distance = distance
        self._following = following
    }

    private var coords: [CLLocationCoordinate2D] {
        points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    var body: some View {
        Map(position: $camera, interactionModes: interactive ? .all : []) {
            if coords.count >= 2 {
                MapPolyline(coordinates: coords)
                    .stroke(Color(hex: 0x0A0C0D), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: coords)
                    .stroke(GB.paper, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            }
            if let first = coords.first {
                Annotation("Start", coordinate: first, anchor: .center) {
                    Circle().fill(GB.asphalt)
                        .overlay(Circle().stroke(GB.greenInk, lineWidth: 3))
                        .frame(width: 14, height: 14)
                }
                .annotationTitles(.hidden)
            }
            if let car = coords.last {
                Annotation("You", coordinate: car, anchor: .center) {
                    PulseDot(color: GB.greenInk, size: 14)
                        .overlay(Circle().stroke(GB.night, lineWidth: 2.5))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .mapControlVisibility(.hidden)
        .onMapCameraChange(frequency: .onEnd) { context in
            // A drag by hand stops the camera following until Follow is tapped again.
            if interactive, let car = coords.last {
                let center = context.camera.centerCoordinate
                let moved = abs(center.latitude - car.latitude) + abs(center.longitude - car.longitude)
                if moved > 0.002 { following = false }
            }
        }
        .onAppear { recenter(animated: false) }
        .onChange(of: points.count) { recenter(animated: true) }
        .onChange(of: following) { _, on in if on { recenter(animated: true) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live map of this drive, \(points.count < 2 ? "waiting for GPS" : "route so far")")
    }

    private func recenter(animated: Bool) {
        guard following else { return }
        guard let car = coords.last else {
            camera = .userLocation(fallback: .automatic)
            return
        }
        let next = MapCameraPosition.camera(MapCamera(centerCoordinate: car, distance: distance, heading: 0, pitch: 0))
        if animated && !reduceMotion {
            withAnimation(.easeInOut(duration: 0.9)) { camera = next }
        } else {
            camera = next
        }
    }
}
