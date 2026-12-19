import SwiftUI
import MapKit

/// Full-screen map of one drive: pan and zoom freely, see the stops, open it in Apple Maps.
struct RouteMapScreen: View {
    let drive: Drive
    let points: [GeoPoint]
    let stops: [RouteStop]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DriveRouteMap(points: points, stops: stops, interactive: true, drawsIn: false)
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                HStack(alignment: .top) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(GB.paper)
                        .frame(width: 44, height: 44)
                        .background(GB.night.opacity(0.85), in: Circle())
                    Spacer()
                    Button(action: openInMaps) {
                        Label("Open in Maps", systemImage: "arrow.up.forward.app")
                            .font(GBType.text(.subheadline, .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .foregroundStyle(GB.paper)
                            .background(GB.night.opacity(0.85), in: Capsule())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .overlay(alignment: .bottom) {
                RouteMapLegend(drive: drive, stops: stops.count)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            .background(GB.asphalt)
            .preferredColorScheme(.dark)
    }

    /// Driving directions from the drive's start to its end in Apple Maps.
    private func openInMaps() {
        guard let a = points.first, let b = points.last else { return }
        let from = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: a.lat, longitude: a.lon)))
        from.name = drive.startName.isEmpty ? "Start" : drive.startName
        let to = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: b.lat, longitude: b.lon)))
        to.name = drive.endName.isEmpty ? "End" : drive.endName
        MKMapItem.openMaps(with: [from, to], launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}

/// Bottom strip on the full-screen map: miles, time span and stop count.
private struct RouteMapLegend: View {
    let drive: Drive
    let stops: Int

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Fmt.miles(drive.miles)) mi").font(GBType.figure(22)).foregroundStyle(GB.paper)
                Text("\(drive.startDate.formatted(date: .omitted, time: .shortened))–\(drive.endDate.formatted(date: .omitted, time: .shortened))")
                    .font(GBType.figure(12, bold: false)).foregroundStyle(GB.mute)
            }
            Spacer()
            HStack(spacing: 12) {
                LegendMark(text: "Start") { Circle().strokeBorder(GB.greenInk, lineWidth: 2.5) }
                if stops > 0 {
                    LegendMark(text: "\(stops) \(stops == 1 ? "stop" : "stops")") { Circle().fill(GB.raised) }
                }
                LegendMark(text: "End") { Circle().fill(GB.yellow) }
            }
        }
        .padding(14)
        .background(GB.card.opacity(0.96), in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}

private struct LegendMark<Dot: View>: View {
    let text: String
    @ViewBuilder var dot: Dot
    var body: some View {
        HStack(spacing: 5) {
            dot.frame(width: 10, height: 10)
            Text(text).font(GBType.text(.caption, .medium)).foregroundStyle(GB.fog)
        }
    }
}
