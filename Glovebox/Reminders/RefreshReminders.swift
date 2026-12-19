import SwiftUI
import UserNotifications

/// Local notifications that tell Landon to refresh the app in SideStore before its 7-day
/// signature runs out. The date math is in `GloveboxCore/RefreshReminder.swift`.
@MainActor
enum RefreshReminders {
    static let enabledKey = "refresh.enabled"
    static let manualKey = "refresh.manualDate"
    private static let sigKey = "refresh.executableStamp"
    private static let firstSeenKey = "refresh.firstSeen"

    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var manualDate: Date? { UserDefaults.standard.object(forKey: manualKey) as? Date }

    /// When this build was first seen running. The app's own file changes whenever SideStore
    /// installs or re-signs it, so a new stamp means a fresh signature.
    static func installedAt(now: Date = .now) -> Date {
        let defaults = UserDefaults.standard
        let modified = (try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate
        let stamp = modified.map { String(Int($0.timeIntervalSince1970)) } ?? "unknown"
        if defaults.string(forKey: sigKey) != stamp || defaults.object(forKey: firstSeenKey) == nil {
            defaults.set(stamp, forKey: sigKey)
            defaults.set(now, forKey: firstSeenKey)
        }
        return defaults.object(forKey: firstSeenKey) as? Date ?? now
    }

    /// The expiry date of the signature in the app's provisioning profile, when SideStore left one.
    static func profileExpiry() -> Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return ProvisioningProfile.expirationDate(from: data)
    }

    static func currentExpiry(now: Date = .now) -> RefreshExpiry? {
        RefreshReminder.expiry(profileExpiry: profileExpiry(), manualRefreshedAt: manualDate,
                               installedAt: installedAt(now: now), now: now)
    }

    static func sourceText(_ s: RefreshSource) -> String {
        switch s {
        case .profile: return "from the app's signature"
        case .manual: return "from the date you entered"
        case .installDate: return "estimated from when this build was installed"
        }
    }

    /// Replaces the pending reminders. Run when the app opens (a refresh moves the date) and when a setting changes.
    static func reschedule(now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        let ids = ["dayBefore", "hoursBefore", "expired"].map { "refresh." + $0 }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard enabled, let expiry = currentExpiry(now: now) else { return }
        let slots = RefreshReminder.slots(expiry: expiry.date, now: now)
        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            for slot in slots {
                let content = UNMutableNotificationContent()
                (content.title, content.body) = text(slot.kind, expiry: expiry.date)
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: slot.fire)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: slot.id, content: content, trigger: trigger))
            }
            DebugLog.shared.add("Refresh reminders set for \(slots.count) time(s); expiry \(expiry.date.formatted())")
        }
    }

    private static func text(_ kind: RefreshKind, expiry: Date) -> (String, String) {
        let when = expiry.formatted(date: .abbreviated, time: .shortened)
        let tail = " If SideStore already refreshed it, open Glovebox once and this goes away."
        switch kind {
        case .dayBefore:
            return ("Refresh Glovebox in SideStore", "Its signature runs out around \(when). Open SideStore and refresh Glovebox so drives keep logging." + tail)
        case .hoursBefore:
            return ("Glovebox expires in a few hours", "Open SideStore and refresh Glovebox now (due \(when))." + tail)
        case .expired:
            return ("Glovebox may have stopped opening", "Open SideStore and refresh it. Drives are not logged while it is expired.")
        }
    }
}

/// Settings > SideStore refresh reminder.
struct RefreshReminderView: View {
    @AppStorage(RefreshReminders.enabledKey) private var on = true
    @State private var manual: Date = RefreshReminders.manualDate ?? .now
    @State private var hasManual = RefreshReminders.manualDate != nil
    @State private var expiry = RefreshReminders.currentExpiry()
    @State private var notifications: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Form {
            Section {
                if let e = expiry {
                    let days = RefreshReminder.daysLeft(until: e.date, now: .now)
                    LabeledContent("Signature runs out", value: e.date.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Time left", value: days < 0 ? "Expired" : days == 0 ? "Under a day" : "\(days) day\(days == 1 ? "" : "s")")
                    Text("Worked out \(RefreshReminders.sourceText(e.source)).").font(GBType.text(.footnote)).foregroundStyle(GB.mute)
                } else {
                    Text("Nothing to refresh: this build is not signed for 7 days.").foregroundStyle(GB.mute)
                }
            } header: { Text("This build") }
            .listRowBackground(Color.card)

            Section {
                Toggle("Remind me before it expires", isOn: $on)
                if on, notifications == .denied {
                    Text("Notifications are off for Glovebox, so reminders can't show. Turn them on in Settings > Glovebox > Notifications.")
                        .font(GBType.text(.footnote)).foregroundStyle(Color.personal)
                }
            } footer: {
                Text("Reminders come about a day before and a few hours before it runs out, and once after if it does (never between 10 pm and 8 am). They are local notifications, so they work without a network.")
            }
            .listRowBackground(Color.card)

            Section {
                Button("I just refreshed it in SideStore") { setManual(.now) }
                Toggle("Set the date myself", isOn: $hasManual)
                if hasManual {
                    DatePicker("Last refreshed", selection: $manual, in: ...Date.now)
                }
            } header: { Text("Tell Glovebox") } footer: {
                Text("Glovebox can't see SideStore. It reads the signature's expiry when it can, and otherwise counts 7 days from when this build first ran. If SideStore refreshes it in the background without opening it, this date can look old, so open Glovebox after refreshing, or tap the button above.")
            }
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("SideStore refresh")
        .navigationBarTitleDisplayMode(.inline)
        .task { notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
        .onChange(of: on) { _, new in
            if new { Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) } }
            update()
        }
        .onChange(of: hasManual) { _, new in
            if new { UserDefaults.standard.set(manual, forKey: RefreshReminders.manualKey) }
            else { UserDefaults.standard.removeObject(forKey: RefreshReminders.manualKey) }
            update()
        }
        .onChange(of: manual) { _, new in
            if hasManual { UserDefaults.standard.set(new, forKey: RefreshReminders.manualKey); update() }
        }
    }

    private func setManual(_ d: Date) {
        manual = d
        hasManual = true
        UserDefaults.standard.set(d, forKey: RefreshReminders.manualKey)
        update()
    }

    private func update() {
        RefreshReminders.reschedule()
        expiry = RefreshReminders.currentExpiry()
    }
}
