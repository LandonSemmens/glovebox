import SwiftUI
import UIKit
import UserNotifications

/// First-launch walk-through: what Glovebox does, how sorting works, and each permission
/// explained before iOS asks for it. Every step can be skipped; Settings opens it again.
struct OnboardingView: View {
    var onFinish: () -> Void
    @ObservedObject private var tracker = DriveTracker.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = OnboardingView.firstStep
    @State private var forward = true
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @State private var showRestore = false

    private let steps = OnboardingStep.all

    /// Debug builds: CI opens a given step with `-onboardingStep N` for screenshots.
    private static var firstStep: Int {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-onboardingStep"), i + 1 < args.count, let n = Int(args[i + 1]) {
            return min(max(0, n), OnboardingStep.all.count - 1)
        }
        #endif
        return 0
    }
    private var step: OnboardingStep { steps[index] }
    private var isLast: Bool { index == steps.count - 1 }

    private var locationIssue: HealthIssue? {
        tracker.health.first { ["services", "permission", "precise"].contains($0.id) }
    }
    private var motionIssue: HealthIssue? { tracker.health.first { $0.id == "motion" } }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                page
                    .id(index)
                    .transition(reduceMotion ? .opacity : .push(from: forward ? .trailing : .leading))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            buttons
        }
        .background(GB.asphalt.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight: .light), trigger: index)
        .task { await refreshNotifications() }
        .onAppear { tracker.refreshHealth() }
        .onChange(of: scenePhase) { _, p in
            if p == .active { tracker.refreshHealth(); Task { await refreshNotifications() } }
        }
        .sheet(isPresented: $showRestore) { NavigationStack { BackupView() } }
    }

    // MARK: Parts

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack {
                if index > 0 {
                    Button("Back", systemImage: "chevron.left") { go(-1) }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .transition(.opacity)
                }
                Spacer()
                Button("Skip setup", action: finish)
                    .font(GBType.text(.subheadline, .semibold))
                    .foregroundStyle(GB.mute)
                    .frame(minHeight: 44)
            }
            .frame(height: 44)
            ProgressSegments(count: steps.count, current: index)
                .accessibilityElement()
                .accessibilityLabel("Step \(index + 1) of \(steps.count)")
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .foregroundStyle(GB.paper)
        .animation(GBMotion.tap, value: index)
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                OnboardingArtView(art: step.art)
                    .frame(maxWidth: .infinity)
                    .frame(height: 230)
                    .padding(.top, 18)
                    .padding(.bottom, 6)

                Text(step.title)
                    .font(GBType.display(30, .black))
                    .foregroundStyle(GB.paper)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                // Right under the title, so whether it's on never scrolls out of view.
                if step.permission != .none {
                    statusChip.padding(.top, -8)
                }

                ForEach(step.paragraphs, id: \.self) {
                    Text($0)
                        .font(GBType.text(.body))
                        .foregroundStyle(GB.fog)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let without = step.without {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("If you skip it").gbLabel(11, color: GB.yellow)
                        Text(without).font(GBType.text(.subheadline)).foregroundStyle(GB.fog)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GB.card, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityElement(children: .combine)
                }

                if index == 0 {
                    Button("Coming from a backup? Restore it", systemImage: "arrow.down.doc") { showRestore = true }
                        .font(GBType.text(.subheadline, .semibold))
                        .foregroundStyle(GB.greenInk)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if let action {
                Button(action.title, action: action.run)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityHint(action.hint)
                Button(isLast ? "Start using Glovebox" : "Not now") { go(1) }
                    .buttonStyle(SecondaryButtonStyle())
            } else {
                Button(isLast ? "Start using Glovebox" : (index == 0 ? "Get started" : "Next")) { go(1) }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .animation(GBMotion.tap, value: action?.title)
    }

    // MARK: Per-step action and status

    private struct StepAction {
        let title: String
        let hint: String
        let run: () -> Void
    }

    private var action: StepAction? {
        switch step.permission {
        case .location:
            guard let issue = locationIssue else { return nil }
            return StepAction(title: issue.fix == .openSettings ? "Open Settings" : "Allow location",
                              hint: "iOS will ask next, or Settings opens") { tracker.askLocation() }
        case .motion:
            guard let issue = motionIssue else { return nil }
            return StepAction(title: issue.fix == .openSettings ? "Open Settings" : "Allow Motion & Fitness",
                              hint: "iOS will ask next, or Settings opens") { tracker.fix(issue) }
        case .notifications:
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
        case .none:
            return nil
        }
    }

    @ViewBuilder private var statusChip: some View {
        switch step.permission {
        case .location:
            if let issue = locationIssue { StatusChip(on: false, text: issue.title) }
            else { StatusChip(on: true, text: "On: Always and Precise") }
        case .motion:
            if let issue = motionIssue { StatusChip(on: false, text: issue.title) }
            else { StatusChip(on: true, text: "On") }
        case .notifications:
            switch notifications {
            case .authorized, .provisional, .ephemeral: StatusChip(on: true, text: "On")
            case .denied: StatusChip(on: false, text: "Off in Settings")
            default: StatusChip(on: nil, text: "Not asked yet")
            }
        case .none:
            EmptyView()
        }
    }

    private func refreshNotifications() async {
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func go(_ delta: Int) {
        if delta > 0, isLast { finish(); return }
        forward = delta > 0
        withAnimation(GBMotion.pick(GBMotion.move, reduce: reduceMotion)) {
            index = min(max(0, index + delta), steps.count - 1)
        }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Onboarding.doneKey)
        tracker.refreshHealth()
        RefreshReminders.reschedule()
        onFinish()
    }
}

/// One capsule per step; finished and current ones fill in green from the left.
private struct ProgressSegments: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(GB.line)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(i < current ? GB.green : GB.greenInk)
                            .scaleEffect(x: i <= current ? 1 : 0, anchor: .leading)
                    }
                    .frame(height: 4)
            }
        }
        .animation(GBMotion.move, value: current)
    }
}

/// "On", "Off in Settings" or "Not asked yet", with the icon bouncing when it turns on.
private struct StatusChip: View {
    let on: Bool?
    let text: String

    private var color: Color { on == true ? GB.greenInk : (on == false ? GB.yellow : GB.mute) }
    private var symbol: String {
        on == true ? "checkmark.circle.fill" : (on == false ? "exclamationmark.circle.fill" : "circle.dashed")
    }

    var body: some View {
        Label {
            Text(text).font(GBType.text(.subheadline, .semibold))
        } icon: {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: on == true)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(color.opacity(0.12), in: Capsule())
        .animation(GBMotion.tap, value: on)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status: \(text)")
    }
}
