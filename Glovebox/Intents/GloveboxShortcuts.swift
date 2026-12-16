import AppIntents

/// Makes Start drive, End drive and Mark business show up in the Shortcuts app
/// (and in automations such as "When CarPlay connects").
struct GloveboxShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartDriveIntent(),
                    phrases: ["Start a drive in \(.applicationName)"],
                    shortTitle: "Start drive", systemImageName: "car.fill")
        AppShortcut(intent: EndDriveIntent(),
                    phrases: ["End my drive in \(.applicationName)"],
                    shortTitle: "End drive", systemImageName: "flag.checkered")
        AppShortcut(intent: MarkBusinessIntent(),
                    phrases: ["Mark my drive as business in \(.applicationName)"],
                    shortTitle: "Mark business", systemImageName: "briefcase.fill")
    }
}
