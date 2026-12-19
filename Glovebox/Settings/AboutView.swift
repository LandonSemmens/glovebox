import SwiftUI
import WidgetKit

/// Version, where data lives, the tracking log, and the widget link check.
struct AboutView: View {
    @State private var counter = AppGroup.counter

    static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Glovebox").font(GBType.display(28, .black)).foregroundStyle(GB.paper)
                    Text("Version \(Self.version)").font(GBType.figure(13, bold: false)).foregroundStyle(GB.mute)
                    Text("Logs your drives on its own and keeps everything on this phone. No account, no ads.")
                        .font(GBType.text(.subheadline))
                        .foregroundStyle(GB.fog)
                        .padding(.top, 4)
                }
                .padding(.vertical, 8)
            }
            .listRowBackground(GB.card)

            Section {
                NavigationLink { DebugLogView() } label: { SettingsLabel("Tracking log", symbol: "list.bullet.rectangle") }
            } header: {
                SettingsHeader("Diagnostics")
            } footer: {
                SettingsFooter("What the tracker did and when. Useful if a drive went missing.")
            }
            .listRowBackground(GB.card)

            Section {
                HStack {
                    Text("Widget test counter: \(counter)").font(GBType.figure(14, bold: false))
                    Spacer()
                    Button("Add 1") {
                        AppGroup.counter += 1
                        counter = AppGroup.counter
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                }
                Group {
                    Text("Bundle id: \(Bundle.main.bundleIdentifier ?? "none")")
                    Text("App Group: \(AppGroup.id)")
                    Text("Shared folder: \(AppGroup.isAvailable ? "found" : "missing")")
                }
                .font(GBType.figure(12, bold: false))
                .foregroundStyle(GB.fog)
            } header: {
                SettingsHeader("Widget link")
            } footer: {
                SettingsFooter("If the shared folder is missing, widgets can't see your drives. That happens when the app runs inside LiveContainer.")
            }
            .listRowBackground(GB.card)

            Section {
                Text("Overpass and Public Sans fonts are used under the SIL Open Font License 1.1. Maps by Apple.")
                    .font(GBType.text(.footnote))
                    .foregroundStyle(GB.mute)
            } header: {
                SettingsHeader("Credits")
            }
            .listRowBackground(GB.card)
        }
        .asphalt()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
