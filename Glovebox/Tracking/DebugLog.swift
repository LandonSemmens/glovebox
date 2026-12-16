import Foundation
import Combine

/// Timestamped tracking log, kept in a file so it survives relaunches and can be exported.
final class DebugLog: ObservableObject {
    static let shared = DebugLog()

    @Published private(set) var lines: [String] = []
    let fileURL: URL
    private let formatter = DateFormatter()
    private var writesSinceTrim = 0
    private let maxBytes = 2_000_000

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("glovebox-log.txt")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            lines = text.split(separator: "\n").suffix(500).map(String.init)
        }
    }

    func add(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)"
        if Thread.isMainThread {
            store(line)
        } else {
            DispatchQueue.main.async { self.store(line) }
        }
    }

    func clear() {
        lines = []
        try? Data().write(to: fileURL)
    }

    private func store(_ line: String) {
        lines.append(line)
        if lines.count > 600 { lines.removeFirst(lines.count - 500) }
        let data = Data((line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: fileURL) {
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
            try? h.close()
        } else {
            try? data.write(to: fileURL)
        }
        writesSinceTrim += 1
        if writesSinceTrim >= 200 { trim() }
    }

    private func trim() {
        writesSinceTrim = 0
        let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
        guard size > maxBytes, let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        let keep = text.split(separator: "\n").suffix(8000).joined(separator: "\n") + "\n"
        try? keep.write(to: fileURL, atomically: true, encoding: .utf8)
    }
}
