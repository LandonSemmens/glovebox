import Foundation

/// The widget snapshot lives in the App Group's UserDefaults as JSON: the app writes it,
/// the widgets read it. (A shared SwiftData store would need the schema and migrations in
/// the extension too; a small snapshot is simpler and works the same with a free Apple ID.)
enum WidgetSnapshotStore {
    static let key = "widgetSnapshot.v1"
    /// Deep link the widgets open: the To sort tab.
    static let toSortURL = URL(string: "glovebox://tosort")!

    static func read() -> WidgetSnapshot {
        guard let data = AppGroup.defaults?.data(forKey: key),
              let s = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .empty }
        return s
    }

    static func write(_ s: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        AppGroup.defaults?.set(data, forKey: key)
    }
}
