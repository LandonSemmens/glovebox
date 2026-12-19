import SwiftUI
import SwiftData

/// Debug builds only: CI launches the simulator with `-screen <name>` to take screenshots
/// of each screen with sample drives (`-onboarding.done YES` skips the welcome).
/// Release builds (the IPA you install) leave this out entirely.
struct ScreenshotSetup: ViewModifier {
    @Binding var tab: AppTab

    func body(content: Content) -> some View {
        #if DEBUG
        content.modifier(ScreenshotDriver(tab: $tab))
        #else
        content
        #endif
    }
}

#if DEBUG
private struct ScreenshotDriver: ViewModifier {
    @Binding var tab: AppTab
    @Environment(\.modelContext) private var ctx
    @State private var detail: Drive?
    @State private var map: Drive?
    @State private var reports = false

    private static var screen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screen"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    func body(content: Content) -> some View {
        content
            .task { await run() }
            .fullScreenCover(item: $detail) { d in
                NavigationStack { DriveDetailContent(drive: d) }
            }
            .sheet(isPresented: $reports) { NavigationStack { ReportsView() } }
            .fullScreenCover(item: $map) { d in
                let pts = DriveEdits.track(d)
                RouteMapScreen(drive: d, points: pts, stops: StopFinder.stops(pts))
            }
    }

    private func run() async {
        guard let screen = Self.screen, screen != "onboarding" else { return }
        Store.bootstrap(ctx)
        if ((try? ctx.fetchCount(FetchDescriptor<Drive>())) ?? 0) == 0 {
            await SampleDrives.load(ctx)
        }
        switch screen {
        case "drives": tab = .all
        case "summaries": tab = .summaries
        case "settings": tab = .settings
        case "reports":
            try? await Task.sleep(for: .milliseconds(600))
            reports = true
        case "detail", "map":
            let all = (try? ctx.fetch(FetchDescriptor<Drive>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
            let best = all.filter { $0.classification == .business }
                .max { ($0.route?.coordinates.count ?? 0) < ($1.route?.coordinates.count ?? 0) }
            try? await Task.sleep(for: .milliseconds(600))
            if screen == "detail" { detail = best } else { map = best }
        default: tab = .toSort
        }
    }
}
#endif
