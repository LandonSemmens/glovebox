import Foundation
import UserNotifications

extension Notification.Name {
    /// Something outside the app (the evening reminder) asked for the To sort tab.
    static let openToSort = Notification.Name("GloveboxOpenToSort")
}

/// Answers taps on Glovebox notifications. Business and Personal on "Drive logged" sort the
/// drive without opening the app; tapping the evening reminder opens To sort.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    static let loggedCategory = "drive.logged"
    static let nudgeCategory = "tosort.nudge"
    static let businessAction = "sort.business"
    static let personalAction = "sort.personal"
    /// userInfo key: the drive's start time, seconds since 1970.
    static let driveKey = "driveStart"

    /// Run at launch, before launching finishes.
    static func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = shared
        let business = UNNotificationAction(identifier: businessAction, title: "Business", options: [],
                                            icon: UNNotificationActionIcon(systemImageName: "briefcase.fill"))
        let personal = UNNotificationAction(identifier: personalAction, title: "Personal", options: [],
                                            icon: UNNotificationActionIcon(systemImageName: "house.fill"))
        center.setNotificationCategories([
            UNNotificationCategory(identifier: loggedCategory, actions: [business, personal], intentIdentifiers: []),
            UNNotificationCategory(identifier: nudgeCategory, actions: [], intentIdentifiers: []),
        ])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let content = response.notification.request.content
        let start = (content.userInfo[Self.driveKey] as? Double).map { Date(timeIntervalSince1970: $0) }
        let category = content.categoryIdentifier
        Task { @MainActor in
            switch action {
            case Self.businessAction, Self.personalAction:
                if let start { QuickSort.sort(startedAt: start, as: action == Self.businessAction ? .business : .personal) }
            case UNNotificationDefaultActionIdentifier where category == Self.nudgeCategory:
                NotificationCenter.default.post(name: .openToSort, object: nil)
            default:
                break
            }
            completionHandler()
        }
    }
}
