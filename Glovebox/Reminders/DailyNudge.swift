import Foundation
import UserNotifications

/// The evening reminder: "3 drives to sort". Only scheduled while drives are waiting, and
/// rebuilt every time the count changes (WidgetSync calls `reschedule`), so it is never stale.
/// The next three evenings are queued in case the app isn't opened in between.
enum DailyNudge {
    static let enabledKey = "nudge.enabled"
    /// Minutes after midnight. Default 6:00 PM.
    static let minuteKey = "nudge.minute"
    static let defaultMinute = 18 * 60

    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var minute: Int { UserDefaults.standard.object(forKey: minuteKey) as? Int ?? defaultMinute }

    private static let ids = (0..<3).map { "nudge.\($0)" }

    static func reschedule(count: Int, value: Double, now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard enabled, count > 0 else { return }

        let content = UNMutableNotificationContent()
        content.title = count == 1 ? "1 drive to sort" : "\(count) drives to sort"
        content.body = value >= 0.01
            ? "Worth up to \(DriveNotices.money(value)) as business. Sort while you still remember where you went."
            : "Sort while you still remember where you went."
        content.categoryIdentifier = NotificationRouter.nudgeCategory
        content.threadIdentifier = "nudge"

        let cal = Calendar.current
        var day = now
        var made = 0
        for _ in 0..<4 where made < ids.count {
            if let fire = cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day),
               fire > now.addingTimeInterval(60) {
                let parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                center.add(UNNotificationRequest(identifier: ids[made], content: content,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                made += 1
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
    }
}
