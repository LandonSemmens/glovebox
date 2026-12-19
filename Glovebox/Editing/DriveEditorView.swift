import SwiftUI
import SwiftData

/// Add a drive (drive == nil) or edit an existing one.
struct DriveEditorView: View {
    let drive: Drive?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Vehicle.name) private var vehicles: [Vehicle]
    @Query(sort: \Purpose.sortOrder) private var purposes: [Purpose]
    @Query(sort: \Client.name) private var clients: [Client]

    @State private var start = Date().addingTimeInterval(-1800)
    @State private var end = Date()
    @State private var startName = ""
    @State private var endName = ""
    @State private var milesText = ""
    @State private var classification: Classification = .unsorted
    @State private var purpose: Purpose?
    @State private var vehicle: Vehicle?
    @State private var client: Client?
    @State private var showPlace = false
    @State private var notes = ""
    @State private var roundTrip = false
    @State private var loaded = false
    @State private var showSplit = false
    @State private var showMove = false
    @State private var askJoin = false
    @State private var nextDrive: Drive?

    private var miles: Double? { Double(milesText.replacingOccurrences(of: ",", with: ".")) }
    private var canSave: Bool { (miles ?? 0) > 0 && end >= start }

    var body: some View {
        Form {
            if let d = drive, d.hasSuggestion {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(suggestionTitle(d), systemImage: "sparkles").font(GBType.text(.subheadline, .semibold))
                        Text(d.suggestionReason).font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    }
                    Button("Confirm") {
                        EditHistory.shared.perform("Confirmed suggestion", [d]) { Store.accept(d, in: ctx) }
                        dismiss()
                    }
                } header: { Text("Suggested") }
            } else if let d = drive, d.autoSorted, !d.suggestionReason.isEmpty {
                Section {
                    Text("Sorted automatically: \(d.suggestionReason). Change it below if it is wrong.")
                        .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                }
            }
            if let c = drive?.route?.coordinates, c.count >= 4 {
                Section {
                    RouteMapView(coordinates: c, height: 200)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section("When") {
                DatePicker("Start", selection: $start)
                DatePicker("End", selection: $end)
                if end < start { Text("End must be after start.").font(GBType.text(.caption)).foregroundStyle(.red) }
            }
            Section("Where") {
                TextField("From", text: $startName)
                TextField("To", text: $endName)
                if let c = drive?.route?.coordinates, c.count >= 4 {
                    if let p = drive?.endPlace {
                        Label("Ended at your place \"\(p.name)\"", systemImage: "mappin.circle.fill").font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    } else {
                        Button { showPlace = true } label: { Label("Name where this drive ended", systemImage: "mappin.and.ellipse") }
                    }
                }
                HStack {
                    Text("Miles")
                    Spacer()
                    TextField("0.0", text: $milesText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Toggle("Round trip", isOn: Binding(get: { roundTrip }, set: { on in
                    if let m = miles { milesText = Fmt.miles(RoundTrip.miles(m, was: roundTrip, now: on)) }
                    roundTrip = on
                }))
                if roundTrip {
                    Text("Return leg included: \(Fmt.miles((miles ?? 0) / 2)) mi each way. Reports show \"\(RoundTrip.label(endName))\".")
                        .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                }
            }
            Section("Purpose") {
                Picker("Type", selection: $classification) {
                    ForEach(Classification.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: classification) { _, c in
                    if purpose?.classification != c { purpose = nil }
                }
                if classification != .unsorted {
                    Picker("Purpose", selection: $purpose) {
                        Text("None").tag(Purpose?.none)
                        ForEach(purposes.filter { $0.classification == classification }) { Text($0.name).tag(Purpose?.some($0)) }
                    }
                }
                Picker("Vehicle", selection: $vehicle) {
                    Text("None").tag(Vehicle?.none)
                    ForEach(vehicles) { Text($0.name).tag(Vehicle?.some($0)) }
                }
            }
            Section("Client") {
                Picker("Client", selection: $client) {
                    Text("None").tag(Client?.none)
                    ForEach(clients) { Text($0.name).tag(Client?.some($0)) }
                }
                PickContactButton(title: "Pick from Contacts") { name in client = Store.client(named: name, in: ctx) }
            }
            if let drive {
                DriveExpensesSection(drive: drive)
            } else {
                Section("Expenses") {
                    Text("Save the drive first, then add parking, tolls or gas with a receipt photo.")
                        .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                }
            }
            Section("Notes") {
                TextField("Notes", text: $notes, axis: .vertical)
            }
            if let drive {
                Section {
                    Button { showSplit = true } label: { Label("Split at a stop", systemImage: "scissors") }
                        .disabled(!DriveEdits.canSplit(drive))
                    if let next = nextDrive {
                        Button { askJoin = true } label: {
                            Label("Join with next drive (\(next.startDate.formatted(date: .abbreviated, time: .shortened)), \(Fmt.miles(next.miles)) mi)",
                                  systemImage: "link")
                        }
                    }
                    Button { showMove = true } label: { Label("Move start or end on the map", systemImage: "mappin.and.ellipse") }
                        .disabled(!DriveEdits.canMove(drive))
                } header: {
                    Text("Fix this drive")
                } footer: {
                    if !DriveEdits.canSplit(drive) {
                        Text(drive.roundTrip ? "Turn off Round trip to split this drive." : "Split and map editing need a recorded route; this drive was added by hand.")
                    } else {
                        Text("To join several drives, tap Select in the drive list. Undo any of these with the Undo button, the banner, or a shake.")
                    }
                }
                Section {
                    Button("Move to Trash", role: .destructive) {
                        EditHistory.shared.perform("Moved to Trash", [drive]) { Store.trash(drive, in: ctx) }
                        dismiss()
                    }
                }
            }
        }
        .asphalt()
        .navigationTitle(drive == nil ? "Add a drive" : "Drive")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if drive == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!canSave) }
        }
        .onAppear(perform: load)
        .sheet(isPresented: $showSplit) {
            if let drive { NavigationStack { SplitDriveView(drive: drive) { dismiss() } } }
        }
        .sheet(isPresented: $showMove) {
            if let drive { NavigationStack { MoveEndpointView(drive: drive) { dismiss() } } }
        }
        .confirmationDialog("Join these two drives?", isPresented: $askJoin, titleVisibility: .visible) {
            Button("Join") {
                if let drive, let next = nextDrive { DriveEdits.join([drive, next], ctx) }
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They become one drive from \(startName.isEmpty ? "the start" : startName) to \(nextDrive?.endName.isEmpty == false ? nextDrive!.endName : "the end"), with their miles added up.")
        }
        .sheet(isPresented: $showPlace) {
            if let c = drive?.route?.coordinates, c.count >= 4 {
                NavigationStack {
                    PlaceEditorView(place: nil, prefill: PlacePrefill(name: "", address: endName, lat: c[c.count - 2], lon: c[c.count - 1]))
                }
            }
        }
    }

    private func suggestionTitle(_ d: Drive) -> String {
        let kind = Classification(rawValue: d.suggestedClassificationRaw) ?? .business
        var t = kind.label
        if !d.suggestedPurposeName.isEmpty, d.suggestedPurposeName != kind.label { t += ": \(d.suggestedPurposeName)" }
        if !d.suggestedClientName.isEmpty { t += " · \(d.suggestedClientName)" }
        return t
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let d = drive {
            start = d.startDate; end = d.endDate
            startName = d.startName; endName = d.endName
            milesText = Fmt.miles(d.miles)
            classification = d.classification
            purpose = d.purpose; vehicle = d.vehicle; client = d.client; notes = d.notes
            roundTrip = d.roundTrip
            nextDrive = DriveEdits.next(after: d, ctx)
        } else {
            vehicle = vehicles.first { $0.isDefault } ?? vehicles.first
        }
    }

    private func save() {
        let target = drive ?? Drive(startDate: start, endDate: end, startName: startName, endName: endName, miles: miles ?? 0)
        let undo = drive.map { UndoEntry.before([$0]) }
        target.startDate = start; target.endDate = end
        target.startName = startName; target.endName = endName
        target.miles = miles ?? 0
        if target.classification != classification { target.clearSuggestion() }
        target.classification = classification
        target.client = client
        target.purpose = classification == .unsorted ? nil : purpose
        target.vehicle = vehicle
        target.notes = notes
        target.roundTrip = roundTrip
        if drive == nil { target.isManual = true; ctx.insert(target) }
        if classification != .unsorted && target.purpose == nil {
            Store.sort(target, as: classification, in: ctx)
        }
        try? ctx.save()
        WidgetSync.refresh(ctx)
        if let undo { EditHistory.shared.push("Edited drive", undo) }
        if drive == nil, classification == .unsorted { Task { await DriveSorter.run(target, ctx) } }
        dismiss()
    }
}
