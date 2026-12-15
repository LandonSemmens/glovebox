import Foundation

/// Resolves the App Group at runtime. SideStore rewrites the bundle id to
/// "<base>.<TEAMID>" and the group to "group.<base>.<TEAMID>".
enum AppGroup {
    static let baseBundleID = "com.glovebox.app"

    /// Bundle id of the main app, even when called from the extension.
    static var appBundleID: String {
        var id = Bundle.main.bundleIdentifier ?? baseBundleID
        if id.hasSuffix(".widgets") {
            id = String(id.dropLast(".widgets".count))
        } else if let r = id.range(of: ".widgets.") {
            // SideStore form: com.glovebox.app.widgets.TEAMID -> com.glovebox.app.TEAMID
            id = id.replacingCharacters(in: r, with: ".")
        }
        return id
    }

    static var id: String { "group." + appBundleID }

    static var defaults: UserDefaults? { UserDefaults(suiteName: id) }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }

    static var isAvailable: Bool { containerURL != nil }

    static let counterKey = "counter"
    static var counter: Int {
        get { defaults?.integer(forKey: counterKey) ?? 0 }
        set { defaults?.set(newValue, forKey: counterKey) }
    }
}
