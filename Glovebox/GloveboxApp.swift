import SwiftUI
import WidgetKit

@main
struct GloveboxApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var counter = AppGroup.counter

    var body: some View {
        VStack(spacing: 24) {
            Text("Glovebox").font(.largeTitle.bold())
            Text("\(counter)").font(.system(size: 80, weight: .bold, design: .rounded))
            Button("Add 1") {
                AppGroup.counter += 1
                counter = AppGroup.counter
                WidgetCenter.shared.reloadAllTimelines()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            VStack(alignment: .leading, spacing: 6) {
                Text("Bundle id: \(Bundle.main.bundleIdentifier ?? "nil")")
                Text("App Group id: \(AppGroup.id)")
                Text("Container folder: \(AppGroup.isAvailable ? "found" : "missing")")
            }
            .font(.footnote.monospaced())
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        }
        .padding()
    }
}
