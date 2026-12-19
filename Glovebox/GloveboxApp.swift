import SwiftUI
import SwiftData
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Before launch ends, so a notification button that launched the app reaches the router.
        NotificationRouter.install()
        SortBridge.handler = { start, business in
            QuickSort.sort(startedAt: start, as: business ? .business : .personal)
        }
        // Runs for background relaunches too (geofence exit, significant location change).
        DriveTracker.shared.start(launchOptions: launchOptions)
        ReportAutoSaver.registerBackgroundTask()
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

    init() { GBAppearance.apply() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .tint(GB.greenInk)
                .font(GBType.text(.body))
                .task {
                    Store.bootstrap(container.mainContext)
                    await UpdateBackup.runIfNewBuild(container.mainContext)
                }
        }
        .modelContainer(container)
    }
}

enum AppTab: Hashable { case toSort, all, summaries, settings }

struct RootView: View {
    @State private var tab: AppTab = .toSort
    @State private var showOnboarding = !Onboarding.isDone
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil && $0.classificationRaw == "unsorted" })
    private var unsorted: [Drive]

    var body: some View {
        tabs
            .overlay { UndoBanner() }
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingView { showOnboarding = false }
            }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("To sort", systemImage: "arrow.left.arrow.right", value: AppTab.toSort) {
                NavigationStack { ToSortView() }
            }
            .badge(unsorted.count)
            Tab("Drives", systemImage: "car", value: AppTab.all) {
                NavigationStack { AllDrivesView() }
            }
            Tab("Summaries", systemImage: "chart.bar", value: AppTab.summaries) {
                NavigationStack { SummariesView() }
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(ScreenshotSetup(tab: $tab))
        // Tapping a widget opens glovebox://tosort.
        .onOpenURL { url in
            if url.scheme == "glovebox" { tab = .toSort }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openToSort)) { _ in tab = .toSort }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                DriveTracker.shared.appBecameActive()
                WidgetSync.refresh(ctx)
                Task {
                    await DriveSaver.fillMissingNames(ctx)
                    await DriveSorter.runPending(ctx)
                }
                ReportAutoSaver.runIfDue(ctx)
                AutoBackup.runIfDue(ctx)
                RefreshReminders.reschedule()
            case .background:
                DriveTracker.shared.appDidEnterBackground()
                ReportAutoSaver.scheduleNext()
            default:
                break
            }
        }
    }
}
