import ActivityKit
import Foundation

/// The live drive shown on the Lock Screen and in the Dynamic Island.
/// Shared by the app (starts and updates it) and the widget extension (draws it).
struct DriveActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var miles: Double
        /// Miles times the IRS rate for the day of the drive: what it is worth if it is business.
        var value: Double
        var business: Bool
    }

    var startedAt: Date
}
