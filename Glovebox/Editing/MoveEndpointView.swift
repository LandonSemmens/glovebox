import SwiftUI
import SwiftData
import MapKit

/// Move a wrong start or end point: drag the map until the target sits on the right spot.
/// Dropped on the route, the drive is cut there and miles come from the route; dropped off it,
/// a straight leg plus 20% for roads is added (see `EndpointEditor`).
struct MoveEndpointView: View {
    let drive: Drive
    var onDone: () -> Void = {}
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    @State private var which: Endpoint = .end
    @State private var points: [GeoPoint] = []
    @State private var center: CLLocationCoordinate2D?
    @State private var position: MapCameraPosition = .automatic
    @State private var loaded = false

    private var preview: EndpointMove? {
        guard let c = center else { return nil }
        return DriveEdits.preview(drive, which, lat: c.latitude, lon: c.longitude, points: points)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Point", selection: $which) {
                Text("Start").tag(Endpoint.start)
                Text("End").tag(Endpoint.end)
            }
            .pickerStyle(.segmented)
            .padding()
            ZStack {
                Map(position: $position) {
                    if points.count >= 2 {
                        MapPolyline(coordinates: points.map(\.coordinate)).stroke(Color.unsortedGrey.opacity(0.7), lineWidth: 4)
                    }
                    if let p = preview, p.points.count >= 2 {
                        MapPolyline(coordinates: p.points.map(\.coordinate)).stroke(Color.businessBright, lineWidth: 5)
                    }
                    if let first = points.first { Marker("Start", systemImage: "circle.fill", coordinate: first.coordinate).tint(.white) }
                    if let last = points.last { Marker("End", systemImage: "flag.fill", coordinate: last.coordinate).tint(GB.yellow) }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .onMapCameraChange(frequency: .continuous) { context in center = context.region.center }
                // The target stays in the middle; the map moves under it.
                Image(systemName: "scope")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.personal)
                    .shadow(color: .black.opacity(0.6), radius: 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            Form {
                if let p = preview {
                    Section {
                        HStack {
                            Text("Miles")
                            Spacer()
                            Text("\(Fmt.miles(drive.miles)) → \(Fmt.miles(p.miles))").font(GBType.display(17, .extraBold))
                        }
                        Text(explain(p)).font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    } footer: {
                        Text("Drag the map so the target sits where the drive really \(which == .end ? "ended" : "started"). The \(which == .end ? "end" : "start") name is looked up again.")
                    }
                }
            }
            .asphalt()
            .frame(height: 190)
        }
        .background(Color.asphalt)
        .navigationTitle("Move start or end")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if let c = center { DriveEdits.moveEndpoint(drive, which, lat: c.latitude, lon: c.longitude, ctx) }
                    dismiss()
                    onDone()
                }
                .disabled(preview == nil)
            }
        }
        .onAppear(perform: load)
        .onChange(of: which) { _, _ in focus() }
    }

    private func explain(_ p: EndpointMove) -> String {
        let removed = Geo.miles(fromMeters: p.removedMeters), added = Geo.miles(fromMeters: p.addedMeters)
        if p.removedMeters < 1, p.addedMeters < 1 { return "Same spot as now." }
        if p.onRoute { return "On the route: \(Fmt.miles(removed)) mi of route dropped." }
        var s = "Off the route: \(Fmt.miles(added)) mi added (straight line plus 20% for roads)"
        if p.removedMeters >= 1 { s += ", \(Fmt.miles(removed)) mi of route dropped" }
        return s + (drive.roundTrip ? ", doubled for the round trip." : ".")
    }

    private func focus() {
        guard let p = which == .end ? points.last : points.first else { return }
        center = p.coordinate
        position = .camera(MapCamera(centerCoordinate: p.coordinate, distance: 900))
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        points = DriveEdits.track(drive)
        focus()
    }
}
