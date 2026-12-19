import AppIntents
import Foundation

/// "Hey Siri, Glovebox miles this month." Answers out loud from the widget snapshot.
struct MonthMilesIntent: AppIntent {
    static let title: LocalizedStringResource = "Miles this month"
    static let description = IntentDescription("Says how far you've driven this month, the business share and what it's worth.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = SpokenSummary.month(WidgetSnapshotStore.read(), now: .now)
        return .result(dialog: "\(text)")
    }
}

/// "Hey Siri, what was my last drive in Glovebox?"
struct LastDriveIntent: AppIntent {
    static let title: LocalizedStringResource = "Last drive"
    static let description = IntentDescription("Says how long your last drive was, where it went and whether it's sorted.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = SpokenSummary.lastDrive(WidgetSnapshotStore.read(), now: .now)
        return .result(dialog: "\(text)")
    }
}
