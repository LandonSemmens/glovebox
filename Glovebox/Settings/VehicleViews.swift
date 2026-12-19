import SwiftUI
import SwiftData

/// One vehicle: name, default, odometer readings with photos, and this year's totals.
struct VehicleDetailView: View {
    @Bindable var vehicle: Vehicle
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Vehicle.name) private var vehicles: [Vehicle]
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }) private var drives: [Drive]
    @State private var editing: OdometerReading?
    @State private var adding = false

    private var year: Int { Calendar.current.component(.year, from: .now) }
    private var readings: [OdometerReading] { vehicle.readings.sorted { $0.date > $1.date } }

    private var thisYear: MileageReport {
        let mine = drives.filter { $0.vehicle === vehicle }.map(\.logDrive)
        return MileageReport.build(drives: mine, range: .year(year), scope: .all)
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $vehicle.name)
                Toggle("Default for new drives", isOn: Binding(
                    get: { vehicle.isDefault },
                    set: { on in
                        if on { vehicles.forEach { $0.isDefault = ($0 === vehicle) } } else { vehicle.isDefault = false }
                        try? ctx.save()
                    }))
            }
            .listRowBackground(Color.card)

            Section {
                if !readings.contains(where: { Calendar.current.component(.year, from: $0.date) == year }) {
                    Label("No reading for \(String(year)) yet. Take one at the start of each year for your tax records.",
                          systemImage: "exclamationmark.circle")
                        .font(GBType.text(.caption)).foregroundStyle(Color.personal)
                }
                ForEach(readings) { r in
                    Button { editing = r } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(OdometerEntry.text(r.reading)) mi").foregroundStyle(Color.paper)
                                Text(r.date.formatted(date: .abbreviated, time: .omitted)).font(GBType.text(.caption)).foregroundStyle(GB.mute)
                            }
                            Spacer()
                            if !r.photoFile.isEmpty { Image(systemName: "camera.fill").foregroundStyle(GB.mute).accessibilityLabel("Has photo") }
                        }
                    }
                }
                Button { adding = true } label: { Label("Add odometer reading", systemImage: "plus.circle") }
            } header: { Text("Odometer") }
            .listRowBackground(Color.card)

            Section {
                let t = thisYear.totals
                row("Drives", "\(t.drives)")
                row("Miles", ReportFormat.miles(tenths: t.milesTenths))
                row("Business miles", ReportFormat.miles(tenths: t.businessMilesTenths))
                row("Business value", ReportFormat.money(cents: t.valueCents))
                row("Expenses", ReportFormat.money(cents: t.expenseCents))
            } header: { Text("This year") } footer: {
                Text("Reports list each vehicle with its miles, value, expenses and odometer reading.")
            }
            .listRowBackground(Color.card)

            if vehicles.count > 1 {
                Section {
                    Button("Delete vehicle", role: .destructive) {
                        let wasDefault = vehicle.isDefault
                        ctx.delete(vehicle)
                        if wasDefault, let other = vehicles.first(where: { $0 !== vehicle }) { other.isDefault = true }
                        try? ctx.save()
                        dismiss()
                    }
                } footer: { Text("Drives keep their miles; they just lose this vehicle.") }
                .listRowBackground(Color.card)
            }
        }
        .asphalt()
        .navigationTitle(vehicle.name.isEmpty ? "Vehicle" : vehicle.name)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { try? ctx.save() }
        .sheet(item: $editing) { r in NavigationStack { OdometerEditorView(vehicle: vehicle, reading: r) } }
        .sheet(isPresented: $adding) { NavigationStack { OdometerEditorView(vehicle: vehicle, reading: nil) } }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value).foregroundStyle(GB.mute) }
    }
}

struct OdometerEditorView: View {
    let vehicle: Vehicle
    let reading: OdometerReading?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var text = ""
    @State private var photo = ""
    @State private var loaded = false

    private var value: Double? { parseAmount(text.replacingOccurrences(of: ",", with: "")) }

    var body: some View {
        Form {
            Section {
                DatePicker("Date", selection: $date, displayedComponents: .date)
                HStack {
                    Text("Odometer")
                    TextField("45210", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    Text("mi").foregroundStyle(GB.mute)
                }
            } footer: { Text("A reading on or near January 1st gives your yearly report its starting odometer.") }
            Section("Photo") { PhotoField(title: "Odometer", file: $photo) }
            if let reading {
                Section {
                    Button("Delete reading", role: .destructive) {
                        ctx.delete(reading); try? ctx.save(); dismiss()
                    }
                }
            }
        }
        .asphalt()
        .navigationTitle("Odometer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(value == nil) }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let r = reading {
                date = r.date; text = OdometerEntry.text(r.reading).replacingOccurrences(of: ",", with: ""); photo = r.photoFile
            } else if Calendar.current.component(.month, from: .now) == 1 {
                // In January the reading is most likely the start-of-year one.
                date = Calendar.current.date(from: DateComponents(year: Calendar.current.component(.year, from: .now), month: 1, day: 1)) ?? .now
            }
        }
    }

    private func save() {
        let r = reading ?? OdometerReading(date: date, reading: 0)
        r.date = date
        r.reading = value ?? 0
        r.photoFile = photo
        if reading == nil {
            ctx.insert(r)
            r.vehicle = vehicle
        }
        try? ctx.save()
        dismiss()
    }
}
