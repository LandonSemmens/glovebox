import Foundation

/// The Files folder Landon picks for saved reports. iOS only lets an app reach a folder
/// outside its own container through a bookmark made while the picker's access is open, so
/// the bookmark is kept in UserDefaults and resolved again on every save (also in the
/// background). Nothing here needs an entitlement, so it works with a free Apple ID.
enum ReportFolder {
    static let bookmarkKey = "reportFolderBookmark"
    static let nameKey = "reportFolderName"

    enum Failure: LocalizedError {
        case noFolder, unreachable
        var errorDescription: String? {
            switch self {
            case .noFolder: return "No folder chosen yet."
            case .unreachable: return "Glovebox can't open the chosen folder. Pick it again."
            }
        }
    }

    static var isChosen: Bool { UserDefaults.standard.data(forKey: bookmarkKey) != nil }
    static var displayName: String { UserDefaults.standard.string(forKey: nameKey) ?? "" }

    /// Remember the folder the picker returned.
    static func remember(_ url: URL) throws {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        UserDefaults.standard.set(url.lastPathComponent, forKey: nameKey)
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: nameKey)
    }

    private static func resolve() throws -> URL {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { throw Failure.noFolder }
        var stale = false
        let url: URL
        do {
            url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        } catch {
            throw Failure.unreachable
        }
        if stale, url.startAccessingSecurityScopedResource() {
            if let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: bookmarkKey)
            }
            url.stopAccessingSecurityScopedResource()
        }
        return url
    }

    /// Writes the files into the chosen folder, replacing files with the same name.
    static func write(_ files: [(name: String, data: Data)]) throws {
        let dir = try resolve()
        let opened = dir.startAccessingSecurityScopedResource()
        defer { if opened { dir.stopAccessingSecurityScopedResource() } }
        for f in files {
            let dest = dir.appendingPathComponent(f.name)
            var coordinationError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: dest, options: .forReplacing, error: &coordinationError) { url in
                do { try f.data.write(to: url, options: .atomic) } catch { writeError = error }
            }
            if let coordinationError { throw coordinationError }
            if let writeError { throw writeError }
        }
    }
    /// File names in the chosen folder (used to tidy old automatic backups).
    static func listNames() throws -> [String] {
        let dir = try resolve()
        let opened = dir.startAccessingSecurityScopedResource()
        defer { if opened { dir.stopAccessingSecurityScopedResource() } }
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
    }

    /// Deletes the named files from the chosen folder.
    static func remove(_ names: [String]) throws {
        let dir = try resolve()
        let opened = dir.startAccessingSecurityScopedResource()
        defer { if opened { dir.stopAccessingSecurityScopedResource() } }
        for n in names {
            let target = dir.appendingPathComponent(n)
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(writingItemAt: target, options: .forDeleting, error: &coordinationError) { url in
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
