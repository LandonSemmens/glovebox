import ActivityKit
import Foundation

/// The Settings off switch for the live card. On unless Landon turned it off.
enum LiveDriveSetting {
    static let key = "liveActivity.enabled"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// Starts, updates and ends the Live Activity for the drive being recorded.
/// Tracking never depends on this: every failure is logged and ignored.
/// iOS only lets an app start a Live Activity while it is open or when an App Intent
/// runs (widget button, Shortcuts automation). A drive detected purely in the
/// background can't start one without push, so the tracker posts a notification instead.
@MainActor
final class LiveDriveActivity {
    static let shared = LiveDriveActivity()
    private var activity: Activity<DriveActivityAttributes>?
    private var throttle = LiveUpdateThrottle()
    private var startedAt = Date()
    private let log = DebugLog.shared

    private func state(_ miles: Double, _ business: Bool) -> DriveActivityAttributes.ContentState {
        .init(miles: miles, value: miles * MileageRates.rate(on: startedAt), business: business)
    }

    private func adoptExisting() {
        if activity == nil { activity = Activity<DriveActivityAttributes>.activities.first }
    }

    /// Returns quietly when the switch is off, an activity is already running, or iOS refuses.
    func begin(startedAt start: Date, miles: Double, business: Bool) {
        guard LiveDriveSetting.enabled else { return }
        adoptExisting()
        guard activity == nil else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            log.add("Live Activity not started: Live Activities are off for Glovebox in iOS Settings")
            return
        }
        startedAt = start
        do {
            let content = ActivityContent(state: state(miles, business), staleDate: nil)
            activity = try Activity.request(attributes: DriveActivityAttributes(startedAt: start),
                                            content: content, pushType: nil)
            throttle.reset()
            _ = throttle.shouldUpdate(miles: miles, now: Date())
            log.add("Live Activity started")
        } catch {
            log.add("Live Activity not started: \(error.localizedDescription)")
        }
    }

    func update(miles: Double, business: Bool, force: Bool = false) {
        guard LiveDriveSetting.enabled, let activity else { return }
        guard throttle.shouldUpdate(miles: miles, now: Date(), force: force) else { return }
        let content = ActivityContent(state: state(miles, business), staleDate: nil)
        Task { await activity.update(content) }
    }

    /// The drive ended: show the final miles for a moment, then dismiss.
    func end(miles: Double, business: Bool) {
        adoptExisting()
        guard let activity else { return }
        self.activity = nil
        let content = ActivityContent(state: state(miles, business), staleDate: nil)
        Task { await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(20))) }
        log.add("Live Activity ended")
    }

    /// Off switch, or nothing is being recorded: remove every Glovebox activity right away.
    func endAll() {
        let all = Activity<DriveActivityAttributes>.activities
        activity = nil
        guard !all.isEmpty else { return }
        Task { for a in all { await a.end(nil, dismissalPolicy: .immediate) } }
        log.add("Live Activity removed")
    }
}
