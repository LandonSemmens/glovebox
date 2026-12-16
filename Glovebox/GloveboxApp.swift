import SwiftUI
import SwiftData

@main
struct GloveboxApp: App {
    let container: ModelContainer = {
        let schema = Schema([Drive.self, Vehicle.self, Purpose.self, Place.self, Client.self, Route.self, Expense.self])
        do { return try ModelContainer(for: schema) }
        catch { fatalError("Could not open the drive database: \(error)") }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .tint(.businessBright)
                .task { Store.bootstrap(container.mainContext) }
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil && $0.classificationRaw == "unsorted" })
    private var unsorted: [Drive]

    var body: some View {
        TabView {
            Tab("To sort", systemImage: "arrow.left.arrow.right") {
                NavigationStack { DriveListView(mode: .toSort) }
            }
            .badge(unsorted.count)
            Tab("All drives", systemImage: "car") {
                NavigationStack { DriveListView(mode: .all) }
            }
            Tab("Settings", systemImage: "gearshape") {
                NavigationStack { SettingsView() }
            }
        }
    }
}
