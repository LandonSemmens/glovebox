import SwiftUI
import UIKit
import UserNotifications

/// First-launch walk-through that explains each permission before iOS asks for it.
/// Every step can be skipped, and Settings > Welcome and permissions opens it again.
enum Onboarding {
    static let doneKey = "onboarding.done"
    /// While this is false the app does not raise its own notification and motion prompts,
    /// so iOS never asks before the walk-through has explained why.
    static var isDone: Bool { UserDefaults.standard.bool(forKey: doneKey) }
}

private struct Step {
    let symbol: String
    let title: String
    let paragraphs: [String]
    /// What stops working without it.
    let without: String?
}

private let steps: [Step] = [
    Step(symbol: "car.fill", title: "Welcome to Glovebox",
         paragraphs: ["Glovebox logs your drives on its own and keeps your mileage in order for taxes.",
                      "Everything stays on this phone. There is no account, no server and no ads.",
                      "Next: the few things iOS will ask for, and why. Nothing is requested until you tap a button."],
         without: nil),
    Step(symbol: "location.fill", title: "Location: Always, with Precise on",
         paragraphs: ["Glovebox has to notice a drive while the app is closed. That needs location set to Always, and Precise Location on to measure miles accurately.",
                      "iOS asks in two steps: first \"Allow While Using\", then a second prompt to change it to Always. Choose Always both times. The blue status bar pill is normal while a drive is recorded."],
         without: "With only While Using, drives are missed whenever the app isn't open. Without Precise, miles are rough. Glovebox keeps a yellow \"Tracking is off\" banner on the drive lists until this is fixed."),
    Step(symbol: "figure.walk.motion", title: "Motion & Fitness",
         paragraphs: ["Motion tells driving from walking, so a drive starts when you really start moving and ends when you get out and walk away.",
                      "Only the type of movement is used (driving, walking, still). It is not health data and it never leaves the phone."],
         without: "Drives still log, but starts and ends are slower and less exact."),
    Step(symbol: "bell.badge.fill", title: "Notifications",
         paragraphs: ["Used for a short note when a drive is logged, a warning if tracking stops (for example the app was swiped away), and a reminder before SideStore's 7-day signature runs out.",
                      "Nothing is sent to anyone: these are local notifications made on this phone."],
         without: "You won't hear that tracking stopped or that the app is about to expire, so you could lose days of drives without knowing."),
    Step(symbol: "ellipsis.circle.fill", title: "Asked later, only if you use it",
         paragraphs: ["Calendar: only if you turn on calendar matching, to suggest Business when a drive ends near an appointment. Glovebox only reads events.",
                      "Camera and Photos: only when you add a receipt or odometer photo. Photos stay on this phone.",
                      "Contacts: picking a client uses Apple's own picker, so no permission is needed. Files: you pick a folder for reports and backups once."],
         without: nil),
    Step(symbol: "externaldrive.fill.badge.checkmark", title: "Two things to keep it healthy",
         paragraphs: ["Refresh in SideStore every 7 days. Glovebox reminds you a day and a few hours before it runs out.",
                      "Make a backup now and then (Settings > Backup and restore) and keep the file in iCloud Drive or on a computer. Data lives only on this phone, so a backup is the only copy.",
                      "You can open this guide again from Settings."],
         without: nil),
]

struct OnboardingView: View {
    var onFinish: () -> Void
    @ObservedObject private var tracker = DriveTracker.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var index = 0
    @State private var notifications: UNAuthorizationStatus = .notDetermined

    private var step: Step { steps[index] }
    private var isLast: Bool { index == steps.count - 1 }

    private var locationIssue: HealthIssue? {
        tracker.health.first { ["services", "permission", "precise"].contains($0.id) }
    }
    private var motionIssue: HealthIssue? { tracker.health.first { $0.id == "motion" } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Step \(index + 1) of \(steps.count)").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Skip setup") { finish() }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .padding(.horizontal)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: step.symbol)
                        .font(.system(size: 44)).foregroundStyle(Color.businessBright)
                        .accessibilityHidden(true)
                    Text(step.title).font(.display(28)).accessibilityAddTraits(.isHeader)
                    ForEach(step.paragraphs, id: \.self) { Text($0).font(.body) }
                    if let without = step.without {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("If you skip it").font(.subheadline.weight(.bold)).foregroundStyle(Color.personal)
                            Text(without).font(.subheadline)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityElement(children: .combine)
                    }
                    statusRow
                }
                .padding()
            }

            VStack(spacing: 8) {
                if let action = action {
                    Button(action.title) { action.run() }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityHint(action.hint)
                }
                if action == nil || isLast {
                    Button(isLast ? "Start using Glovebox" : "Next") { advance() }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    Button("Not now") { advance() }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding()
        }
        .background(Color.asphalt)
        .task { await refreshNotifications() }
        .onAppear { tracker.refreshHealth() }
        .onChange(of: scenePhase) { _, p in
            if p == .active { tracker.refreshHealth(); Task { await refreshNotifications() } }
        }
    }

    // MARK: Per-step action and status

    private struct StepAction {
        let title: String
        let hint: String
        let run: () -> Void
    }

    private var action: StepAction? {
        switch index {
        case 1:
            guard let issue = locationIssue else { return nil }
            return StepAction(title: issue.fix == .openSettings ? "Open Settings" : "Allow location",
                              hint: "iOS will ask next, or Settings opens") { tracker.askLocation() }
        case 2:
            guard let issue = motionIssue else { return nil }
            return StepAction(title: issue.fix == .openSettings ? "Open Settings" : "Allow Motion & Fitness",
                              hint: "iOS will ask next, or Settings opens") { tracker.fix(issue) }
        case 3:
            switch notifications {
            case .notDetermined:
                return StepAction(title: "Allow notifications", hint: "iOS will ask next") {
                    Task {
                        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                        await refreshNotifications()
                        RefreshReminders.reschedule()
                    }
                }
            case .denied:
                return StepAction(title: "Open Settings", hint: "Opens the Settings app") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            default: return nil
            }
        default: return nil
        }
    }

    @ViewBuilder private var statusRow: some View {
        switch index {
        case 1:
            if let issue = locationIssue {
                status("exclamationmark.circle.fill", issue.title, color: .personal)
            } else {
                status("checkmark.circle.fill", "On: Always and Precise", color: .businessBright)
            }
        case 2:
            if let issue = motionIssue { status("exclamationmark.circle.fill", issue.title, color: .personal) }
            else { status("checkmark.circle.fill", "On", color: .businessBright) }
        case 3:
            switch notifications {
            case .authorized, .provisional, .ephemeral: status("checkmark.circle.fill", "On", color: .businessBright)
            case .denied: status("exclamationmark.circle.fill", "Off in Settings", color: .personal)
            default: status("circle.dashed", "Not asked yet", color: .unsortedGrey)
            }
        default: EmptyView()
        }
    }

    private func status(_ symbol: String, _ text: String, color: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Status: \(text)")
    }

    private func refreshNotifications() async {
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func advance() {
        if isLast { finish() } else { index += 1 }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Onboarding.doneKey)
        tracker.refreshHealth()
        RefreshReminders.reschedule()
        onFinish()
    }
}
