import SwiftUI
import SwiftData
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Runs for background relaunches too (geofence exit, significant location change).
        DriveTracker.shared.start(launchOptions: launchOptions)
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        DriveTracker.shared.appWillTerminate()
    }
}

@main
struct GloveboxApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    let container = Database.container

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
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var ctx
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
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                DriveTracker.shared.appBecameActive()
                Task { await DriveSaver.fillMissingNames(ctx) }
            case .background:
                DriveTracker.shared.appDidEnterBackground()
            default:
                break
            }
        }
    }
}
