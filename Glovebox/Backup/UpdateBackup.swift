import Foundation
import SwiftData

/// The first time a new build opens, save a full backup before anything else touches the
/// data. It goes to Files > On My iPhone > Glovebox > Glovebox backups, and also to the
/// reports folder when one is chosen (that one survives even if the app's data is lost).
/// The last three of these are kept in each place.
@MainActor
enum UpdateBackup {
    static let buildKey = "backup.lastBuildSeen"
    static let prefix = "Before build "
    static let keep = 3

    static var build: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "0"
        let b = info?["CFBundleVersion"] as? String ?? "0"
        return "\(v) (\(b))"
    }

    static func runIfNewBuild(_ ctx: ModelContext) async {
        let defaults = UserDefaults.standard
        let current = build
        guard defaults.string(forKey: buildKey) != current else { return }
        let drives = (try? ctx.fetchCount(FetchDescriptor<Drive>())) ?? 0
        guard drives > 0 else {
            defaults.set(current, forKey: buildKey)
            return
        }
        do {
            let made = try await BackupService.makeFile(ctx)
            let name = prefix + current.replacingOccurrences(of: " ", with: "-") + " " +
                BackupNaming.dateText(.now) + ".zip"
            let folder = BackupFiles.localFolder
            try made.data.write(to: folder.appendingPathComponent(name), options: .atomic)
            prune(local: folder)
            if ReportFolder.isChosen {
                try? ReportFolder.write([(name: name, data: made.data)])
                let names = ((try? ReportFolder.listNames()) ?? []).filter { $0.hasPrefix(prefix) }.sorted()
                if names.count > keep { try? ReportFolder.remove(Array(names.dropLast(keep))) }
            }
            defaults.set(current, forKey: buildKey)
            DebugLog.shared.add("Saved a backup before using build \(current): \(name) (\(made.counts.summary))")
        } catch {
            // Leave the build unmarked so the next launch tries again.
            DebugLog.shared.add("Could not save the update backup: \(error.localizedDescription)")
        }
    }

    private static func prune(local folder: URL) {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(prefix) }
        let byDate = names.sorted {
            let a = (try? fm.attributesOfItem(atPath: folder.appendingPathComponent($0).path)[.modificationDate] as? Date) ?? .distantPast
            let b = (try? fm.attributesOfItem(atPath: folder.appendingPathComponent($1).path)[.modificationDate] as? Date) ?? .distantPast
            return a < b
        }
        for n in byDate.dropLast(keep) { try? fm.removeItem(at: folder.appendingPathComponent(n)) }
    }
}
