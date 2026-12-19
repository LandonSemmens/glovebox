import SwiftUI
import MapKit

/// A recorded drive on a real map: the route draws itself in from start to end, numbered
/// circles mark where the car stopped along the way, green ring = start, yellow dot = end.
struct DriveRouteMap: View {
    let points: [GeoPoint]
    let stops: [RouteStop]
    var interactive = false
    var drawsIn = true

    @State private var camera: MapCameraPosition = .automatic
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var coords: [CLLocationCoordinate2D] {
        points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    var body: some View {
        let all = coords
        let visible = Array(all.prefix(max(2, shown)))
        Map(position: $camera, interactionModes: interactive ? .all : []) {
            if visible.count >= 2 {
                MapPolyline(coordinates: visible)
                    .stroke(Color(hex: 0x0A0C0D), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: visible)
                    .stroke(GB.paper, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(Array(stops.enumerated()), id: \.offset) { i, s in
                if s.arriveIndex < visible.count {
                    Annotation("Stop \(i + 1)", coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon), anchor: .center) {
                        Text("\(i + 1)")
                            .font(GBType.figure(11))
                            .foregroundStyle(GB.paper)
                            .frame(width: 22, height: 22)
                            .background(GB.raised, in: Circle())
                            .overlay(Circle().stroke(GB.night, lineWidth: 2))
                    }
                    .annotationTitles(.hidden)
                }
            }
            if let first = all.first {
                Annotation("Start", coordinate: first, anchor: .center) {
                    Circle().fill(GB.asphalt)
                        .overlay(Circle().stroke(GB.greenInk, lineWidth: 3))
                        .frame(width: 16, height: 16)
                }
                .annotationTitles(.hidden)
            }
            if let last = all.last, shown >= all.count {
                Annotation("End", coordinate: last, anchor: .center) {
                    Circle().fill(GB.yellow)
                        .overlay(Circle().stroke(GB.asphalt, lineWidth: 2.5))
                        .frame(width: 17, height: 17)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .mapControlVisibility(interactive ? .automatic : .hidden)
        .task(id: points.count) { await drawIn() }
    }

    /// Reveals the route point by point over about 0.8 s with an ease-out, once.
    private func drawIn() async {
        let n = coords.count
        guard drawsIn, !reduceMotion, n > 2 else {
            shown = n
            return
        }
        shown = 2
        let frames = 28
        for f in 1...frames {
            try? await Task.sleep(for: .milliseconds(28))
            if Task.isCancelled { break }
            let t = Double(f) / Double(frames)
            let eased = 1 - pow(1 - t, 3)
            shown = max(2, Int((Double(n) * eased).rounded(.up)))
        }
        shown = n
    }
}
