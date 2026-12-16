import SwiftUI
import SwiftData
import WidgetKit

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Vehicle.name) private var vehicles: [Vehicle]
    @Query(sort: \Purpose.sortOrder) private var purposes: [Purpose]
    @Query(filter: #Predicate<Drive> { $0.deletedAt != nil }) private var trashed: [Drive]
    @ObservedObject private var tracker = DriveTracker.shared
    @AppStorage(LiveDriveSetting.key) private var liveOn = true
    @AppStorage(Notify.enabledKey) private var notifyOn = true
    @State private var counter = AppGroup.counter
    @State private var newVehicle = ""
    @State private var newPurpose = ""
    @State private var newPurposeType: Classification = .business
    @State private var showWelcome = false

    var body: some View {
        List {
            Section("Tracking") {
                NavigationLink { TrackingView() } label: {
                    HStack {
                        Text("Automatic tracking")
                        Spacer()
                        Text(tracker.trackingOn ? tracker.phase.label : "Off")
                            .foregroundStyle(tracker.trackingOn ? Color.secondary : Color.personal)
                    }
                }
            }
            .listRowBackground(Color.card)

            Section {
                Toggle("Live drive card", isOn: $liveOn)
                Toggle("Drive notifications", isOn: $notifyOn)
                NavigationLink("Start drives from your car") { ShortcutsGuideView() }
            } header: {
                Text("Live drive")
            } footer: {
                Text("The live card shows miles and value on the Lock Screen and in the Dynamic Island while you drive. Turning it off removes it; tracking keeps running.")
            }
            .listRowBackground(Color.card)
            .onChange(of: liveOn) { _, on in
                if on {
                    if tracker.phase == .driving {
                        LiveDriveActivity.shared.begin(startedAt: tracker.driveStartedAt ?? Date(), miles: tracker.liveMiles,
                                                       business: tracker.markedBusiness)
                    }
                } else {
                    LiveDriveActivity.shared.endAll()
                }
            }
            .onChange(of: notifyOn) { _, on in if on { Notify.requestPermission() } }

            Section {
                NavigationLink("Work hours, places, calendar, clients") { SortingSettingsView() }
            } header: {
                Text("Auto-sorting")
            } footer: {
                Text("Suggest Business or Personal from your work hours, repeat routes, named places and calendar, each labeled with why.")
            }
            .listRowBackground(Color.card)

            Section {
                NavigationLink("Reports and saved folder") { ReportsView() }
            } header: {
                Text("Reports")
            } footer: {
                Text("PDF and CSV mileage reports for any dates, saved to a Files folder you pick.")
            }
            .listRowBackground(Color.card)

            Section {
                NavigationLink("Backup and restore") { BackupView() }
                NavigationLink {
                    RefreshReminderView()
                } label: {
                    HStack {
                        Text("SideStore refresh reminder")
                        Spacer()
                        if let e = RefreshReminders.currentExpiry() {
                            let d = RefreshReminder.daysLeft(until: e.date, now: .now)
                            Text(d < 0 ? "Expired" : "\(d) d left").foregroundStyle(d <= 1 ? Color.personal : Color.secondary)
                        }
                    }
                }
                Button("Welcome and permissions") { showWelcome = true }
            } header: {
                Text("Care and backup")
            } footer: {
                Text("Glovebox is sideloaded, so SideStore must re-sign it every 7 days, and its data lives only on this phone. Keep a backup file somewhere else.")
            }
            .listRowBackground(Color.card)

            Section("Drives") {
                NavigationLink("Trash (\(trashed.count))") { TrashView() }
                Button("Load sample drives") { Store.loadSamples(ctx) }
                Button("Remove sample drives", role: .destructive) { EditHistory.shared.clear(); Store.removeSamples(ctx) }
            }
            .listRowBackground(Color.card)

            Section {
                ForEach(vehicles) { v in
                    NavigationLink { VehicleDetailView(vehicle: v) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.name)
                                Text(odometerLine(v)).font(.caption)
                                    .foregroundStyle(hasReadingThisYear(v) ? Color.secondary : Color.personal)
                            }
                            Spacer()
                            if v.isDefault { Text("Default").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                .onDelete { idx in
                    for i in idx where vehicles.count > 1 { ctx.delete(vehicles[i]) }
                    try? ctx.save()
                }
                HStack {
                    TextField("Add vehicle", text: $newVehicle)
                    Button("Add") {
                        let n = newVehicle.trimmingCharacters(in: .whitespaces)
                        guard !n.isEmpty else { return }
                        ctx.insert(Vehicle(name: n)); newVehicle = ""; try? ctx.save()
                    }
                }
            } header: {
                Text("Vehicles")
            } footer: {
                Text("Tap a vehicle for its odometer readings (with a photo) and this year's totals. Each drive's vehicle is set in the drive.")
            }
            .listRowBackground(Color.card)

            Section("Purposes") {
                ForEach(purposes) { p in
                    HStack {
                        Circle().fill(p.classification.color).frame(width: 8, height: 8)
                        Text(p.name)
                    }
                }
                .onDelete { idx in
                    for i in idx where !purposes[i].isBuiltIn { ctx.delete(purposes[i]) }
                    try? ctx.save()
                }
                Picker("New purpose is", selection: $newPurposeType) {
                    Text("Business").tag(Classification.business)
                    Text("Personal").tag(Classification.personal)
                }
                HStack {
                    TextField("Add purpose", text: $newPurpose)
                    Button("Add") {
                        let n = newPurpose.trimmingCharacters(in: .whitespaces)
                        guard !n.isEmpty else { return }
                        ctx.insert(Purpose(name: n, classification: newPurposeType, sortOrder: purposes.count))
                        newPurpose = ""; try? ctx.save()
                    }
                }
            }
            .listRowBackground(Color.card)

            Section("Diagnostics (Phase 0 widget test)") {
                HStack {
                    Text("Counter: \(counter)")
                    Spacer()
                    Button("Add 1") {
                        AppGroup.counter += 1
                        counter = AppGroup.counter
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                }
                Group {
                    Text("Bundle id: \(Bundle.main.bundleIdentifier ?? "nil")")
                    Text("App Group id: \(AppGroup.id)")
                    Text("Container folder: \(AppGroup.isAvailable ? "found" : "missing")")
                }
                .font(.footnote.monospaced())
            }
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("Settings")
        .toolbar { EditButton() }
        .fullScreenCover(isPresented: $showWelcome) { OnboardingView { showWelcome = false } }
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

struct TrashView: View {
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<Drive> { $0.deletedAt != nil }, sort: \Drive.deletedAt, order: .reverse)
    private var trashed: [Drive]

    var body: some View {
        List {
            if trashed.isEmpty {
                Text("Trash is empty. Deleted drives stay here for 30 days.").foregroundStyle(.secondary)
                    .listRowBackground(Color.card)
            }
            ForEach(trashed) { d in
                DriveRow(drive: d)
                    .listRowBackground(Color.card)
                    .swipeActions(edge: .leading) {
                        Button { d.deletedAt = nil; try? ctx.save(); WidgetSync.refresh(ctx) } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
                            .tint(.business)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            EditHistory.shared.clear()
                            ctx.delete(d); try? ctx.save(); WidgetSync.refresh(ctx)
                        } label: { Label("Delete", systemImage: "trash") }
                    }
            }
        }
        .asphalt()
        .navigationTitle("Trash")
    }
}
