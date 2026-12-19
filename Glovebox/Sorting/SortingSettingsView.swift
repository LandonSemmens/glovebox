import SwiftUI
import SwiftData

/// Settings > Auto-sorting: suggestions, work hours, frequent routes, calendar, places, clients.
struct SortingSettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var places: [Place]
    @Query private var clients: [Client]
    @AppStorage(SortSettings.suggestKey) private var suggest = true
    @AppStorage(SortSettings.autoKey) private var auto = true
    @AppStorage(SortSettings.routesKey) private var routes = true
    @AppStorage(SortSettings.calendarKey) private var calendarOn = false
    @AppStorage(SortSettings.workOnKey) private var workOn = false
    @AppStorage(SortSettings.workDaysKey) private var workDays = WorkSchedule.mondayToFriday
    @AppStorage(SortSettings.workStartKey) private var workStart = 9 * 60
    @AppStorage(SortSettings.workEndKey) private var workEnd = 17 * 60
    @AppStorage(SortSettings.workPersonalKey) private var workPersonal = false
    @State private var calendarMessage = ""
    @State private var rechecking = false
    @State private var rechecked: Int?

    private let dayOrder = [2, 3, 4, 5, 6, 7, 1]
    private let dayLetters = [1: "S", 2: "M", 3: "T", 4: "W", 5: "T", 6: "F", 7: "S"]
    private let dayNames = [1: "Sunday", 2: "Monday", 3: "Tuesday", 4: "Wednesday", 5: "Thursday", 6: "Friday", 7: "Saturday"]

    var body: some View {
        List {
            Section {
                Toggle("Suggest a purpose for new drives", isOn: $suggest)
                Toggle("Sort the sure ones for me", isOn: $auto).disabled(!suggest)
            } header: {
                Text("Suggestions")
            } footer: {
                Text("Each drive in To sort shows what Glovebox thinks and why, such as \"Frequent route\" or \"Calendar: Smith\". One tap confirms it. With the second switch on, a drive that a named place, a client's calendar event or a route you have driven three times the same way points at is sorted for you. Those drives wait under \"Sorted for you\" on To sort until you say they look right, and any of them can be sent back. Work hours alone never sort a drive by themselves.")
            }
            .listRowBackground(Color.card)

            Section {
                Toggle("Use work hours", isOn: $workOn)
                if workOn {
                    DatePicker("From", selection: minutes($workStart), displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: minutes($workEnd), displayedComponents: .hourAndMinute)
                    HStack(spacing: 6) {
                        ForEach(dayOrder, id: \.self) { d in
                            let on = WorkSchedule(daysMask: workDays).isWorkDay(d)
                            Button { workDays = WorkSchedule.setting(d, on: !on, in: workDays) } label: {
                                Text(dayLetters[d] ?? "")
                                    .font(GBType.text(.subheadline, .bold))
                                    .frame(width: 34, height: 34)
                                    .background(on ? Color.businessBright : Color.asphalt, in: Circle())
                                    .foregroundStyle(on ? Color.asphalt : Color.paper)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(dayNames[d] ?? "")
                            .accessibilityValue(on ? "work day" : "day off")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Toggle("Suggest Personal outside these hours", isOn: $workPersonal)
                }
            } header: {
                Text("Work hours")
            } footer: {
                Text(workOn ? "A drive that starts \(WorkSchedule(enabled: true, daysMask: workDays, startMinute: workStart, endMinute: workEnd).summary()) is suggested as Business." : "Drives that start inside your work hours are suggested as Business.")
            }
            .listRowBackground(Color.card)

            Section {
                Toggle("Learn from repeat routes", isOn: $routes)
                NavigationLink("Frequent drives") { FrequentDrivesView() }
            } header: {
                Text("Frequent drives")
            } footer: {
                Text("When a drive repeats a route you have sorted before (same start and end, either direction), it gets the same purpose.")
            }
            .listRowBackground(Color.card)

            Section {
                Toggle("Match calendar events", isOn: $calendarOn)
                if !calendarMessage.isEmpty { Text(calendarMessage).font(GBType.text(.caption)).foregroundStyle(Color.personal) }
            } header: {
                Text("Calendar")
            } footer: {
                Text("If a drive ends near a calendar event's address around its time, it is suggested as Business, with the event or client name. Glovebox only reads events on this phone; it never changes or sends them. iOS calls the permission \"full access\" because it has no read-only level.")
            }
            .listRowBackground(Color.card)
            .onChange(of: calendarOn) { _, on in
                guard on else { return }
                calendarMessage = ""
                Task {
                    if await CalendarSource.shared.requestAccess() { return }
                    calendarOn = false
                    calendarMessage = "Calendar access is off. Turn it on in the iPhone's Settings app under Glovebox > Calendars."
                }
            }

            Section {
                NavigationLink {
                    PlacesView()
                } label: { HStack { Text("Named places"); Spacer(); Text("\(places.count)").foregroundStyle(GB.mute) } }
                NavigationLink {
                    ClientsView()
                } label: { HStack { Text("Clients"); Spacer(); Text("\(clients.count)").foregroundStyle(GB.mute) } }
            } header: {
                Text("Places and clients")
            } footer: {
                Text("A named place gives drive ends a name and can carry a default purpose. A client attached to a drive shows in reports with per-client mileage.")
            }
            .listRowBackground(Color.card)

            Section {
                Button {
                    rechecking = true
                    Task {
                        rechecked = await DriveSorter.recheckAll(ctx)
                        rechecking = false
                    }
                } label: {
                    HStack {
                        Text("Check drives in To sort again")
                        if rechecking { Spacer(); ProgressView() }
                    }
                }
                .disabled(rechecking || !suggest)
                if let n = rechecked {
                    Text(n == 0 ? "No suggestions for the drives in To sort." : "\(n) drive\(n == 1 ? "" : "s") in To sort now carry a suggestion.")
                        .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                }
            } footer: {
                Text("Run this after changing rules, adding a place or a client.")
            }
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("Auto-sorting")
    }

    /// A time stored as minutes after midnight, shown as a time picker.
    private func minutes(_ m: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: m.wrappedValue / 60, minute: m.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                m.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }
}

/// Routes driven again and again, with the purpose they usually get.
struct FrequentDrivesView: View {
    @Environment(\.modelContext) private var ctx
    @State private var clusters: [RouteCluster] = []
    @State private var loaded = false

    var body: some View {
        List {
            if loaded && clusters.isEmpty {
                Text("No repeat routes yet. Sort a few drives and the routes you drive twice or more show up here.")
                    .foregroundStyle(GB.mute).listRowBackground(Color.card)
            }
            ForEach(Array(clusters.enumerated()), id: \.offset) { _, c in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(c.startName.isEmpty ? "Start" : c.startName) ⇄ \(c.endName.isEmpty ? "End" : c.endName)")
                        .font(GBType.text(.subheadline, .semibold)).lineLimit(1)
                    Text("\(c.count) drives · \(Fmt.miles(c.miles)) mi · \(summary(c))")
                        .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                }
                .listRowBackground(Color.card)
            }
        }
        .asphalt()
        .navigationTitle("Frequent drives")
        .task {
            clusters = RouteClusterer.clusters(from: DriveSorter.history(ctx, includeSamples: true)).prefix(50).map { $0 }
            loaded = true
        }
    }

    private func summary(_ c: RouteCluster) -> String {
        switch c.dominantKind {
        case .business: return c.purpose.isEmpty ? "Business" : "Business: \(c.purpose)"
        case .personal: return c.purpose.isEmpty ? "Personal" : "Personal: \(c.purpose)"
        case .unsorted: return "Mixed"
        }
    }
}

/// Clients, with this year's business miles for each.
struct ClientsView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Client.name) private var clients: [Client]
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil && $0.classificationRaw == "business" })
    private var business: [Drive]
    @State private var newName = ""

    private var yearStart: Date { Calendar.current.date(from: DateComponents(year: Calendar.current.component(.year, from: .now), month: 1, day: 1)) ?? .distantPast }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Add a client by name", text: $newName)
                    Button("Add") {
                        _ = Store.client(named: newName, in: ctx)
                        newName = ""
                        try? ctx.save()
                    }
                }
                PickContactButton(title: "Add from Contacts") { name in
                    _ = Store.client(named: name, in: ctx)
                    try? ctx.save()
                }
            } footer: {
                Text("Picking from Contacts opens Apple's contact list. Glovebox only receives the name of the contact you tap.")
            }
            .listRowBackground(Color.card)

            Section("Clients") {
                if clients.isEmpty { Text("No clients yet.").foregroundStyle(GB.mute) }
                ForEach(clients) { c in
                    let mine = business.filter { $0.client === c && $0.startDate >= yearStart }
                    HStack {
                        Text(c.name)
                        Spacer()
                        Text("\(Fmt.miles(mine.map(\.miles).reduce(0, +))) mi this year")
                            .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    }
                }
                .onDelete { idx in
                    for i in idx { ctx.delete(clients[i]) }
                    try? ctx.save()
                }
            }
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("Clients")
        .toolbar { EditButton() }
    }
}
