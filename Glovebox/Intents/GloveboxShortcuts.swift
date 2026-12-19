import AppIntents

/// Makes Start drive, End drive, Mark business and the two questions (miles this month,
/// last drive) show up in Siri and the Shortcuts app (and in automations such as "When CarPlay connects").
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
        AppShortcut(intent: MonthMilesIntent(),
                    phrases: ["\(.applicationName) miles this month",
                              "How many miles this month in \(.applicationName)",
                              "How far have I driven this month in \(.applicationName)"],
                    shortTitle: "Miles this month", systemImageName: "road.lanes")
        AppShortcut(intent: LastDriveIntent(),
                    phrases: ["What was my last drive in \(.applicationName)",
                              "\(.applicationName) last drive"],
                    shortTitle: "Last drive", systemImageName: "car.rear")
    }
}
