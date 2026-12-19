import SwiftUI
import SwiftData

/// Your vehicles. Tap one for its odometer readings and this year's totals.
struct VehiclesListView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Vehicle.name) private var vehicles: [Vehicle]
    @State private var newName = ""

    var body: some View {
        List {
            Section {
                ForEach(vehicles) { v in
                    NavigationLink { VehicleDetailView(vehicle: v) } label: { row(v) }
                }
                .onDelete(perform: delete)
            } footer: {
                SettingsFooter("Swipe left to delete; there's always at least one. Each drive's vehicle is set on the drive.")
            }
            .listRowBackground(GB.card)

            Section {
                HStack {
                    TextField("Add a vehicle", text: $newName)
                        .font(GBType.text(.body))
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .font(GBType.text(.body, .semibold))
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .listRowBackground(GB.card)
        }
        .asphalt()
        .navigationTitle("Vehicles")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ v: Vehicle) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(v.name).font(GBType.text(.body, .medium)).foregroundStyle(GB.paper)
                if v.isDefault {
                    Text("Default").gbLabel(10, color: GB.greenInk)
                }
            }
            Text(odometerLine(v))
                .font(GBType.text(.caption))
                .foregroundStyle(hasReadingThisYear(v) ? GB.mute : GB.yellow)
        }
        .padding(.vertical, 4)
    }

    private func add() {
        let n = newName.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        ctx.insert(Vehicle(name: n))
        newName = ""
        try? ctx.save()
    }

    private func delete(_ idx: IndexSet) {
        for i in idx where vehicles.count > 1 { ctx.delete(vehicles[i]) }
        try? ctx.save()
    }

    private func hasReadingThisYear(_ v: Vehicle) -> Bool {
        let y = Calendar.current.component(.year, from: .now)
        return v.readings.contains { Calendar.current.component(.year, from: $0.date) == y }
    }

    private func odometerLine(_ v: Vehicle) -> String {
        guard let r = v.readings.max(by: { $0.date < $1.date }) else { return "No odometer reading yet" }
        let base = "Odometer \(OdometerEntry.text(r.reading)) on \(r.date.formatted(date: .abbreviated, time: .omitted))"
        return hasReadingThisYear(v) ? base : base + " · add this year's"
    }
}
