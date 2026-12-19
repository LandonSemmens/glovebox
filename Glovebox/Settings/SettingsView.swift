import SwiftUI
import SwiftData

/// Settings, top to bottom: is tracking working, what each purpose is worth, the live drive,
/// sorting, your vehicles and purposes, reports and backups, drives and Trash, then About.
struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<Drive> { $0.deletedAt != nil }) private var trashed: [Drive]
    @Query(filter: #Predicate<Drive> { $0.isSample }) private var samples: [Drive]
    @Query private var vehicles: [Vehicle]
    @Query private var purposes: [Purpose]
    @ObservedObject private var tracker = DriveTracker.shared
    @AppStorage(LiveDriveSetting.key) private var liveOn = true
    @AppStorage(Notify.enabledKey) private var notifyOn = true
    @AppStorage(DailyNudge.enabledKey) private var nudgeOn = true
    @AppStorage(DailyNudge.minuteKey) private var nudgeMinute = DailyNudge.defaultMinute
    @State private var showWelcome = false
    @State private var loadingSamples = false

    /// The reminder time as a date today, for the picker.
    private var nudgeTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: nudgeMinute / 60, minute: nudgeMinute % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            nudgeMinute = (c.hour ?? 18) * 60 + (c.minute ?? 0)
        }
    }

    var body: some View {
        List {
            Section {
                TrackingStatusRow()
            }
            .listRowBackground(GB.card)

            PurposeWorthSection()

            Section {
                Toggle(isOn: $liveOn) { SettingsLabel("Show drives in Dynamic Island", symbol: "capsule.inset.filled") }
                Toggle(isOn: $notifyOn) { SettingsLabel("Drive notifications", symbol: "bell") }
                NavigationLink { ShortcutsGuideView() } label: { SettingsLabel("Start drives from your car", symbol: "car.side") }
            } header: {
                SettingsHeader("Live drive")
            } footer: {
                SettingsFooter("While you drive, miles and value show on the Lock Screen and in the Dynamic Island. Turning it off hides them; tracking keeps running.")
            }
            .listRowBackground(GB.card)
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
                Toggle(isOn: $nudgeOn) { SettingsLabel("Remind me to sort", symbol: "moon.stars") }
                if nudgeOn {
                    DatePicker(selection: nudgeTime, displayedComponents: .hourAndMinute) {
                        SettingsLabel("Time", symbol: "clock")
                    }
                }
            } header: {
                SettingsHeader("Evening reminder")
            } footer: {
                SettingsFooter("Only on days drives are waiting; tapping it opens To sort. To sort one drive without opening the app, press and hold its Drive logged note.")
            }
            .listRowBackground(GB.card)
            .onChange(of: nudgeOn) { _, on in
                if on { Notify.requestPermission() }
                WidgetSync.refresh(ctx)
            }
            .onChange(of: nudgeMinute) { _, _ in WidgetSync.refresh(ctx) }

            Section {
                NavigationLink { SortingSettingsView() } label: {
                    SettingsLabel("Auto-sorting", symbol: "sparkles", detail: "Hours, places, calendar")
                }
                NavigationLink { VehiclesListView() } label: {
                    SettingsLabel("Vehicles", symbol: "car.2", detail: "\(vehicles.count)")
                }
                NavigationLink { PurposesListView() } label: {
                    SettingsLabel("Purposes", symbol: "tag", detail: "\(purposes.count)")
                }
            } header: {
                SettingsHeader("Sorting")
            } footer: {
                SettingsFooter("Glovebox suggests Business or Personal from your work hours, repeat routes, named places and calendar, and says why.")
            }
            .listRowBackground(GB.card)

            Section {
                NavigationLink { ReportsView() } label: { SettingsLabel("Reports", symbol: "doc.text", detail: "PDF and CSV") }
                NavigationLink { BackupView() } label: { SettingsLabel("Backup and restore", symbol: "externaldrive") }
                NavigationLink { RefreshReminderView() } label: {
                    SettingsLabel("SideStore refresh reminder", symbol: "arrow.clockwise", detail: refreshDetail,
                                  detailColor: refreshUrgent ? GB.yellow : GB.mute)
                }
            } header: {
                SettingsHeader("Reports and backup")
            } footer: {
                SettingsFooter("Your drives live only on this phone. Keep a backup file somewhere else, like iCloud Drive.")
            }
            .listRowBackground(GB.card)

            Section {
                NavigationLink { TrashView() } label: {
                    SettingsLabel("Trash", symbol: "trash", detail: trashed.isEmpty ? "Empty" : "\(trashed.count)")
                }
                if samples.isEmpty {
                    Button(action: loadSamples) {
                        HStack {
                            SettingsLabel("Load sample drives", symbol: "map")
                            if loadingSamples { ProgressView().tint(GB.mute) }
                        }
                    }
                    .disabled(loadingSamples)
                } else {
                    Button(role: .destructive) {
                        EditHistory.shared.clear()
                        Store.removeSamples(ctx)
                    } label: {
                        SettingsLabel("Remove \(samples.count) sample drives", symbol: "map", tint: GB.coral)
                    }
                }
            } header: {
                SettingsHeader("Drives")
            }
            .listRowBackground(GB.card)

            Section {
                Button { showWelcome = true } label: { SettingsLabel("Welcome and permissions", symbol: "hand.wave") }
                NavigationLink { AboutView() } label: { SettingsLabel("About and diagnostics", symbol: "info.circle", detail: AboutView.version) }
            } header: {
                SettingsHeader("About")
            }
            .listRowBackground(GB.card)
        }
        .asphalt()
        .navigationTitle("Settings")
        .fullScreenCover(isPresented: $showWelcome) { OnboardingView { showWelcome = false } }
    }

    private var refreshDays: Int? {
        RefreshReminders.currentExpiry().map { RefreshReminder.daysLeft(until: $0.date, now: .now) }
    }
    private var refreshDetail: String? {
        guard let d = refreshDays else { return nil }
        return d < 0 ? "Expired" : "\(d) d left"
    }
    private var refreshUrgent: Bool { (refreshDays ?? 9) <= 1 }

    private func loadSamples() {
        loadingSamples = true
        Task {
            await SampleDrives.load(ctx)
            loadingSamples = false
        }
    }
}

/// Is automatic tracking on, and what is it doing right now. Opens Tracking.
private struct TrackingStatusRow: View {
    @ObservedObject private var tracker = DriveTracker.shared

    private var problem: Bool { !tracker.trackingOn || tracker.health.contains { $0.blocking } }

    var body: some View {
        NavigationLink { TrackingView() } label: {
            HStack(spacing: 14) {
                ZStack {
                    if problem {
                        Circle().fill(GB.yellow).frame(width: 12, height: 12)
                    } else {
                        PulseDot()
                    }
                }
                .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automatic tracking")
                        .font(GBType.text(.body, .semibold))
                        .foregroundStyle(GB.paper)
                    Text(problem ? "Off. Tap to see what's needed." : tracker.phase.label)
                        .font(GBType.text(.footnote))
                        .foregroundStyle(problem ? GB.yellow : GB.mute)
                        .contentTransition(.opacity)
                }
            }
            .padding(.vertical, 6)
        }
        .accessibilityLabel(problem ? "Automatic tracking is off" : "Automatic tracking: \(tracker.phase.label)")
    }
}

/// One settings row: an SF Symbol, a title and an optional value on the right.
struct SettingsLabel: View {
    let title: String
    let symbol: String
    var detail: String? = nil
    var detailColor: Color = GB.mute
    var tint: Color = GB.paper

    init(_ title: String, symbol: String, detail: String? = nil, detailColor: Color = GB.mute, tint: Color = GB.paper) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.detailColor = detailColor
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint == GB.paper ? GB.fog : tint)
                .frame(width: 26)
                .accessibilityHidden(true)
            Text(title)
                .font(GBType.text(.body))
                .foregroundStyle(tint)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(GBType.text(.subheadline))
                    .foregroundStyle(detailColor)
            }
        }
        .frame(minHeight: 32)
    }
}

struct SettingsHeader: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).gbLabel(11) }
}

struct SettingsFooter: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(GBType.text(.footnote)).foregroundStyle(GB.dim)
    }
}
