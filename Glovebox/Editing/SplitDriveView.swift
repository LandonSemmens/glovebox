import SwiftUI
import SwiftData
import MapKit

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

/// Split a drive in two at a stop it made, or at any point on its route.
struct SplitDriveView: View {
    let drive: Drive
    var onDone: () -> Void = {}
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    @State private var points: [GeoPoint] = []
    @State private var stops: [RouteStop] = []
    @State private var endFirst = 1
    @State private var startSecond = 1
    @State private var position: MapCameraPosition = .automatic
    @State private var loaded = false

    private var preview: SplitResult? {
        DriveSplit.split(points, miles: drive.miles, endFirst: endFirst, startSecond: startSecond)
    }

    var body: some View {
        VStack(spacing: 0) {
            map.frame(height: 320)
            Form {
                Section {
                    if stops.isEmpty {
                        Text(drive.route?.times.isEmpty == false
                             ? "No pauses found on this drive. Tap the map or use the slider to pick where to split."
                             : "This drive was saved before Glovebox kept times along the route, so pauses can't be found. Tap the map or use the slider.")
                            .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    }
                    ForEach(Array(stops.enumerated()), id: \.offset) { i, s in
                        Button { pick(s) } label: {
                            HStack {
                                Image(systemName: "\(i + 1).circle.fill").foregroundStyle(Color.personal)
                                VStack(alignment: .leading) {
                                    Text("Stopped \(minutes(s.duration))").foregroundStyle(Color.paper)
                                    Text("\(s.arrive.formatted(date: .omitted, time: .shortened)) to \(s.leave.formatted(date: .omitted, time: .shortened))")
                                        .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                                }
                                Spacer()
                                if endFirst == s.arriveIndex, startSecond == s.leaveIndex {
                                    Image(systemName: "checkmark").foregroundStyle(Color.businessBright)
                                }
                            }
                        }
                    }
                } header: { Text("Stops on this drive") }

                if points.count >= 4 {
                    Section {
                        Slider(value: Binding(get: { Double(endFirst) },
                                              set: { let i = Int($0.rounded()); endFirst = i; startSecond = i }),
                               in: 1...Double(points.count - 2), step: 1)
                        Text("Or tap the route on the map.").font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    } header: { Text("Any point") }
                }

                if let p = preview {
                    Section {
                        half("1", miles: p.firstMiles, from: drive.startDate, to: p.firstEnd, color: .businessBright)
                        half("2", miles: p.secondMiles, from: p.secondStart, to: drive.endDate, color: .personal)
                    } header: { Text("Result") } footer: {
                        Text("Miles are shared out by route length, so the two add up to \(Fmt.miles(drive.miles)) mi. Both halves keep this drive's purpose, vehicle and client; expenses stay on the first.")
                    }
                }
            }
            .asphalt()
        }
        .background(Color.asphalt)
        .navigationTitle("Split drive")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Split") {
                    DriveEdits.split(drive, endFirst: endFirst, startSecond: startSecond, ctx)
                    dismiss()
                    onDone()
                }
                .disabled(preview == nil)
            }
        }
        .onAppear(perform: load)
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $position) {
                if preview != nil {
                    MapPolyline(coordinates: points[0...endFirst].map(\.coordinate)).stroke(Color.businessBright, lineWidth: 5)
                    MapPolyline(coordinates: points[startSecond...].map(\.coordinate)).stroke(Color.personal, lineWidth: 5)
                } else if points.count >= 2 {
                    MapPolyline(coordinates: points.map(\.coordinate)).stroke(Color.unsortedGrey, lineWidth: 5)
                }
                ForEach(Array(stops.enumerated()), id: \.offset) { i, s in
                    Annotation("Stop \(i + 1)", coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon)) {
                        Text("\(i + 1)").font(GBType.label(10)).foregroundStyle(Color.asphalt)
                            .frame(width: 20, height: 20).background(Color.personal, in: Circle())
                    }
                }
                if let first = points.first { Marker("Start", systemImage: "circle.fill", coordinate: first.coordinate).tint(.white) }
                if let last = points.last { Marker("End", systemImage: "flag.fill", coordinate: last.coordinate).tint(GB.yellow) }
                if points.indices.contains(endFirst) {
                    Annotation("Split here", coordinate: points[endFirst].coordinate) {
                        Image(systemName: "scissors").font(GBType.text(.caption, .bold)).foregroundStyle(Color.asphalt)
                            .frame(width: 28, height: 28).background(Color.paper, in: Circle())
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .onTapGesture { screen in
                guard let c = proxy.convert(screen, from: .local),
                      let i = DriveSplit.nearestSplitIndex(points, lat: c.latitude, lon: c.longitude) else { return }
                endFirst = i
                startSecond = i
            }
        }
    }

    private func half(_ n: String, miles: Double, from: Date, to: Date, color: Color) -> some View {
        HStack {
            Image(systemName: "\(n).square.fill").foregroundStyle(color)
            Text("\(from.formatted(date: .omitted, time: .shortened)) to \(to.formatted(date: .omitted, time: .shortened))")
            Spacer()
            Text("\(Fmt.miles(miles)) mi").font(GBType.display(16, .extraBold))
        }
    }

    private func minutes(_ s: TimeInterval) -> String {
        let m = Int((s / 60).rounded())
        return m < 1 ? "under a minute" : (m == 1 ? "1 min" : "\(m) min")
    }

    private func pick(_ s: RouteStop) {
        endFirst = s.arriveIndex
        startSecond = s.leaveIndex
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        points = DriveEdits.track(drive)
        stops = StopFinder.stops(points)
        if let s = stops.first {
            pick(s)
        } else {
            let mid = max(1, min(points.count - 2, points.count / 2))
            endFirst = mid
            startSecond = mid
        }
    }
}
