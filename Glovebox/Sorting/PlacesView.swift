import SwiftUI
import SwiftData
import MapKit

/// A spot to start the place editor from (a drive's end, or a search result).
struct PlacePrefill {
    var name: String
    var address: String
    var lat: Double
    var lon: Double
}

struct PlacesView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Place.name) private var places: [Place]
    @State private var showAdd = false

    var body: some View {
        List {
            if places.isEmpty {
                Text("No places yet. Name your office, home, a client's shop or a job site, and drives that end there will show its name and can sort themselves.")
                    .foregroundStyle(GB.mute)
                    .listRowBackground(Color.card)
            }
            ForEach(places) { p in
                NavigationLink { PlaceEditorView(place: p) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name).font(GBType.text(.subheadline, .semibold))
                        Text(subtitle(p)).font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    }
                }
                .listRowBackground(Color.card)
            }
            .onDelete { idx in
                for i in idx { ctx.delete(places[i]) }
                try? ctx.save()
            }
        }
        .asphalt()
        .navigationTitle("Named places")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add a place")
            }
        }
        .sheet(isPresented: $showAdd) { NavigationStack { PlaceEditorView(place: nil) } }
    }

    private func subtitle(_ p: Place) -> String {
        var s = "\(Int(p.radius)) m"
        if p.classification != .unsorted {
            s += " · \(p.classification.label)"
            if !p.purposeName.isEmpty { s += ": \(p.purposeName)" }
        }
        if !p.clientName.isEmpty { s += " · \(p.clientName)" }
        return s
    }
}

struct PlaceEditorView: View {
    let place: Place?
    var prefill: PlacePrefill? = nil
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Purpose.sortOrder) private var purposes: [Purpose]

    @State private var name = ""
    @State private var address = ""
    @State private var lat: Double?
    @State private var lon: Double?
    @State private var radius = PlaceMatcher.defaultRadius
    @State private var classification: Classification = .unsorted
    @State private var purposeName = ""
    @State private var clientName = ""
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var stops: [PlacePrefill] = []
    @State private var loaded = false

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && lat != nil && lon != nil }

    var body: some View {
        Form {
            Section("Place") {
                TextField("Name (Office, Smith & Co, Job site)", text: $name)
                if !address.isEmpty { Text(address).font(GBType.text(.caption)).foregroundStyle(GB.mute) }
            }

            Section {
                HStack {
                    TextField("Search an address or business", text: $query)
                        .submitLabel(.search)
                        .onSubmit { Task { await search() } }
                    if searching { ProgressView() }
                }
                ForEach(results, id: \.self) { item in
                    Button { choose(item) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? "Place").foregroundStyle(Color.paper)
                            Text(item.placemark.title ?? "").font(GBType.text(.caption)).foregroundStyle(GB.mute)
                        }
                    }
                }
                if !stops.isEmpty {
                    Menu {
                        ForEach(Array(stops.enumerated()), id: \.offset) { _, s in
                            Button(s.name.isEmpty ? "Unnamed stop" : s.name) { use(s) }
                        }
                    } label: { Label("Use a place I drove to", systemImage: "car") }
                }
            } header: {
                Text("Find it")
            } footer: {
                Text("Search the map, or pick a stop from a recent drive.")
            }

            if let lat, let lon {
                Section {
                    let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                    Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: max(radius * 5, 700),
                                                                    longitudinalMeters: max(radius * 5, 700)))) {
                        MapCircle(center: c, radius: radius)
                            .foregroundStyle(Color.businessBright.opacity(0.25))
                            .stroke(Color.businessBright, lineWidth: 2)
                    }
                    .frame(height: 180)
                    .allowsHitTesting(false)
                    .id("\(lat),\(lon),\(Int(radius))")
                    .listRowInsets(EdgeInsets())
                    VStack(alignment: .leading) {
                        Text("Radius: \(Int(radius)) m (\(Int((radius * 3.28084).rounded())) ft)")
                        Slider(value: $radius, in: 50...1000, step: 25)
                    }
                } header: {
                    Text("Size")
                } footer: {
                    Text("A drive that starts or ends inside the circle counts as being here.")
                }
            }

            Section {
                Picker("Drives here are", selection: $classification) {
                    Text("Not decided").tag(Classification.unsorted)
                    Text("Business").tag(Classification.business)
                    Text("Personal").tag(Classification.personal)
                }
                if classification != .unsorted {
                    Picker("Purpose", selection: $purposeName) {
                        Text("Plain \(classification.label)").tag("")
                        ForEach(purposes.filter { $0.classification == classification }) { Text($0.name).tag($0.name) }
                    }
                }
                if classification == .business {
                    HStack {
                        TextField("Client (optional)", text: $clientName)
                        PickContactButton(title: "") { clientName = $0 }.labelStyle(.iconOnly)
                    }
                }
            } header: {
                Text("Default for drives here")
            } footer: {
                Text("A drive that ends here arrives with this purpose filled in, labeled \"Place: \(name.isEmpty ? "name" : name)\". One tap confirms.")
            }

            if let place {
                Section {
                    Button("Delete place", role: .destructive) {
                        ctx.delete(place); try? ctx.save(); dismiss()
                    }
                }
            }
        }
        .asphalt()
        .navigationTitle(place == nil ? "Add a place" : "Place")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if place == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!canSave) }
        }
        .onAppear(perform: load)
        .onChange(of: classification) { _, c in
            if let p = purposes.first(where: { $0.name == purposeName }), p.classification != c { purposeName = "" }
            if c != .business { clientName = "" }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let p = place {
            name = p.name; address = p.address; lat = p.latitude; lon = p.longitude; radius = p.radius
            classification = p.classification; purposeName = p.purposeName; clientName = p.clientName
        } else if let f = prefill {
            use(f)
        }
        stops = recentStops()
    }

    private func use(_ s: PlacePrefill) {
        if name.isEmpty { name = s.name }
        address = s.address
        lat = s.lat
        lon = s.lon
    }

    private func choose(_ item: MKMapItem) {
        let c = item.placemark.coordinate
        use(PlacePrefill(name: item.name ?? "", address: item.placemark.title ?? "", lat: c.latitude, lon: c.longitude))
        results = []
        query = ""
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        defer { searching = false }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        if let lat, let lon {
            req.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                            latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        results = (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
    }

    /// Where recent drives ended, newest first, one per name.
    private func recentStops() -> [PlacePrefill] {
        var fd = FetchDescriptor<Drive>(predicate: #Predicate { $0.deletedAt == nil && !$0.isSample },
                                        sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        fd.fetchLimit = 40
        var seen = Set<String>()
        var out: [PlacePrefill] = []
        for d in (try? ctx.fetch(fd)) ?? [] {
            guard let c = d.route?.coordinates, c.count >= 4 else { continue }
            let key = d.endName.lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            out.append(PlacePrefill(name: d.endName, address: d.endName, lat: c[c.count - 2], lon: c[c.count - 1]))
            if out.count >= 12 { break }
        }
        return out
    }

    private func save() {
        guard let lat, let lon else { return }
        let target = place ?? Place(name: "")
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.address = address
        target.latitude = lat
        target.longitude = lon
        target.radius = radius
        target.classification = classification
        target.purposeName = classification == .unsorted ? "" : purposeName
        target.clientName = clientName.trimmingCharacters(in: .whitespaces)
        if place == nil { ctx.insert(target) }
        try? ctx.save()
        Task { await DriveSorter.placesChanged(ctx) }
        dismiss()
    }
}
