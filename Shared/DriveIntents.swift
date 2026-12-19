import AppIntents
import Foundation

enum DriveCommand {
    case start, end, markBusiness
}

/// The intents live in both the app and the widget extension (the Live Activity buttons
/// need the types), but the drive logic lives in the app. The app installs the handler at
/// launch; iOS runs a LiveActivityIntent in the app's process, so the handler is there.
enum DriveBridge {
    @MainActor static var handler: ((DriveCommand) -> Void)?
}

struct StartDriveIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start drive"
    static let description = IntentDescription("Starts recording a drive right now, for example when your phone connects to your car.")

    func perform() async throws -> some IntentResult {
        await MainActor.run { DriveBridge.handler?(.start) }
        return .result()
    }
}

struct EndDriveIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End drive"
    static let description = IntentDescription("Ends the drive being recorded and saves it.")

    func perform() async throws -> some IntentResult {
        await MainActor.run { DriveBridge.handler?(.end) }
        return .result()
    }
}

struct MarkBusinessIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Mark drive as business"
    static let description = IntentDescription("Marks the drive being recorded as business, so it arrives already sorted.")

    func perform() async throws -> some IntentResult {
        await MainActor.run { DriveBridge.handler?(.markBusiness) }
        return .result()
    }
}

/// Sorting from the To sort widget. The widget runs in its own process; like the Live Activity
/// buttons, this intent runs in the app's process, where the database is.
enum SortBridge {
    @MainActor static var handler: ((Date, Bool) -> Void)?
}

struct SortDriveIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Sort a drive"
    static let description = IntentDescription("Marks one drive as business or personal.")
    static let isDiscoverable = false

    @Parameter(title: "Drive start") var driveStart: Double
    @Parameter(title: "Business") var business: Bool

    init() {}

    init(driveStart: Date, business: Bool) {
        self.driveStart = driveStart.timeIntervalSince1970
        self.business = business
    }

    func perform() async throws -> some IntentResult {
        let start = Date(timeIntervalSince1970: driveStart)
        let isBusiness = business
        await MainActor.run { SortBridge.handler?(start, isBusiness) }
        return .result()
    }
}
