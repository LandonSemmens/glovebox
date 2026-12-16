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
