import Foundation

// Backup and restore (Phase 8): the file format, version check, merge rules, file names and the
// automatic-backup schedule. Reading the database and writing it back is in the app
// (`Glovebox/Backup/`); everything that can be decided without SwiftData is here and unit tested.
//
// A backup is one zip file:
//   manifest.json   format name, version, when, counts, photo list (read first)
//   data.json       every drive (with route and expenses), vehicle (with odometer readings),
//                   purpose, place, client and the settings that matter
//   photos/<name>   receipt and odometer photos, under the same names the app stores them with
// Records point at each other by name (a drive names its vehicle), so a backup can be merged
// into a phone that already has data.

enum BackupFormat {
    static let id = "glovebox-backup"
    /// Bump when `BackupData` changes in a way an older app can't read. `BackupCodec.unpack`
    /// refuses newer files and can convert older ones.
    static let version = 1
}

enum BackupSetting: Codable, Equatable {
    case bool(Bool), int(Int), double(Double), string(String)

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        self = .string(try c.decode(String.self))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        }
    }
}

struct BackupRoute: Codable, Equatable {
    var coordinates: [Double]
    var times: [Double]
}

struct BackupExpense: Codable, Equatable {
    var kind: String
    var amount: Double
    var date: Date
    var note: String
    var receiptFile: String
}

struct BackupDrive: Codable, Equatable {
    var startDate: Date
    var endDate: Date
    var startName: String
    var endName: String
    var miles: Double
    var classification: String
    var notes: String
    var parking: Double
    var tolls: Double
    var isManual: Bool
    var isSample: Bool
    var deletedAt: Date?
    var roundTrip: Bool
    var suggestedClassification: String
    var suggestedPurposeName: String
    var suggestedClientName: String
    var suggestionReason: String
    var suggestionConfidence: Double
    var autoSorted: Bool
    var purpose: String?
    var vehicle: String?
    var client: String?
    var startPlace: String?
    var endPlace: String?
    var route: BackupRoute?
    var expenses: [BackupExpense]
}

struct BackupReading: Codable, Equatable {
    var date: Date
    var reading: Double
    var photoFile: String
}

struct BackupVehicle: Codable, Equatable {
    var name: String
    var isDefault: Bool
    var startOdometer: Double
    var readings: [BackupReading]
}

struct BackupPurpose: Codable, Equatable {
    var name: String
    var classification: String
    var sortOrder: Int
    var isBuiltIn: Bool
}

struct BackupPlace: Codable, Equatable {
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var radius: Double
    var classification: String
    var purposeName: String
    var clientName: String
}

struct BackupData: Codable, Equatable {
    var vehicles: [BackupVehicle] = []
    var purposes: [BackupPurpose] = []
    var places: [BackupPlace] = []
    var clients: [String] = []
    var drives: [BackupDrive] = []
    var settings: [String: BackupSetting] = [:]

    /// Photo file names the records point to, each once.
    var photoFiles: [String] {
        var seen = Set<String>()
        var out: [String] = []
        let all = drives.flatMap { $0.expenses.map(\.receiptFile) } + vehicles.flatMap { $0.readings.map(\.photoFile) }
        for f in all where !f.isEmpty && seen.insert(f).inserted { out.append(f) }
        return out
    }

    var expenseCount: Int { drives.reduce(0) { $0 + $1.expenses.count } }
    var readingCount: Int { vehicles.reduce(0) { $0 + $1.readings.count } }
    var isEmpty: Bool { drives.isEmpty && vehicles.isEmpty && places.isEmpty && clients.isEmpty && purposes.isEmpty }
}

struct BackupCounts: Codable, Equatable {
    var drives: Int
    var vehicles: Int
    var places: Int
    var clients: Int
    var purposes: Int
    var expenses: Int
    var readings: Int
    var photos: Int

    init(_ d: BackupData) {
        drives = d.drives.count
        vehicles = d.vehicles.count
        places = d.places.count
        clients = d.clients.count
        purposes = d.purposes.count
        expenses = d.expenseCount
        readings = d.readingCount
        photos = d.photoFiles.count
    }

    /// "312 drives, 2 vehicles, 18 expenses, 7 photos"
    var summary: String {
        func n(_ v: Int, _ one: String, _ many: String) -> String { "\(v) \(v == 1 ? one : many)" }
        var parts = [n(drives, "drive", "drives"), n(vehicles, "vehicle", "vehicles")]
        if expenses > 0 { parts.append(n(expenses, "expense", "expenses")) }
        if places > 0 { parts.append(n(places, "place", "places")) }
        if clients > 0 { parts.append(n(clients, "client", "clients")) }
        if photos > 0 { parts.append(n(photos, "photo", "photos")) }
        return parts.joined(separator: ", ")
    }
}

struct BackupManifest: Codable, Equatable {
    var format: String
    var version: Int
    var createdAt: Date
    var app: String
    var counts: BackupCounts
    var photos: [String]
}

enum BackupError: LocalizedError, Equatable {
    case notABackup
    case newerVersion(Int)
    case damaged(String)

    var errorDescription: String? {
        switch self {
        case .notABackup: return "This file is not a Glovebox backup."
        case .newerVersion(let v): return "This backup was made by a newer Glovebox (format \(v)). Update Glovebox, then try again."
        case .damaged(let what): return "The backup is damaged (\(what)). Nothing was changed."
        }
    }
}

/// An opened backup: its manifest, its records and the photo files it carries.
struct BackupPackage {
    var manifest: BackupManifest
    var data: BackupData
    var photos: [String: Data]

    /// Photos the records point to that the file does not contain.
    var missingPhotos: [String] { data.photoFiles.filter { photos[$0] == nil } }
}

enum BackupCodec {
    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }

    /// Photo names come from the file, so only plain file names are accepted (no folders, no "..").
    static func isSafePhotoName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 120, !name.hasPrefix(".") else { return false }
        return name.unicodeScalars.allSatisfy { s in
            s.isASCII && (CharacterSet.alphanumerics.contains(s) || s == "." || s == "-" || s == "_")
        }
    }

    static func pack(data: BackupData, photos: [String: Data], createdAt: Date = Date(), app: String = "") throws -> Data {
        let kept = photos.filter { isSafePhotoName($0.key) }
        let manifest = BackupManifest(format: BackupFormat.id, version: BackupFormat.version, createdAt: createdAt,
                                      app: app, counts: BackupCounts(data), photos: kept.keys.sorted())
        var entries = [
            ZipEntry(name: "manifest.json", data: try encoder().encode(manifest)),
            ZipEntry(name: "data.json", data: try encoder().encode(data)),
        ]
        for name in kept.keys.sorted() { entries.append(ZipEntry(name: "photos/" + name, data: kept[name]!)) }
        return try ZipWriter.write(entries, date: createdAt)
    }

    static func unpack(_ file: Data) throws -> BackupPackage {
        let entries: [ZipEntry]
        do { entries = try ZipReader.read(file) }
        catch ZipError.notAZip { throw BackupError.notABackup }
        catch ZipError.corrupt(let what) { throw BackupError.damaged(what) }
        catch { throw BackupError.notABackup }

        guard let manifestEntry = entries.first(where: { $0.name == "manifest.json" }) else { throw BackupError.notABackup }
        guard let manifest = try? JSONDecoder().decode(BackupManifest.self, from: manifestEntry.data),
              manifest.format == BackupFormat.id, manifest.version >= 1 else { throw BackupError.notABackup }
        if manifest.version > BackupFormat.version { throw BackupError.newerVersion(manifest.version) }

        guard let dataEntry = entries.first(where: { $0.name == "data.json" }) else { throw BackupError.damaged("data.json is missing") }
        // Version 1 is the only format so far; a later version converts older files here.
        guard let data = try? JSONDecoder().decode(BackupData.self, from: dataEntry.data) else {
            throw BackupError.damaged("the records can't be read")
        }
        guard BackupCounts(data) == manifest.counts else {
            throw BackupError.damaged("the counts don't match")
        }

        var photos: [String: Data] = [:]
        for e in entries where e.name.hasPrefix("photos/") {
            let name = String(e.name.dropFirst("photos/".count))
            if isSafePhotoName(name) { photos[name] = e.data }
        }
        return BackupPackage(manifest: manifest, data: data, photos: photos)
    }
}

enum BackupMerge {
    /// Two drives are the same drive when they start and end at the same moment (to the millisecond).
    static func driveKey(start: Date, end: Date) -> String {
        "\(Int((start.timeIntervalSince1970 * 1000).rounded()))-\(Int((end.timeIntervalSince1970 * 1000).rounded()))"
    }

    static func nameKey(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func placeKey(_ p: BackupPlace) -> String {
        "\(nameKey(p.name))@\(Int((p.latitude * 10_000).rounded())),\(Int((p.longitude * 10_000).rounded()))"
    }

    static func readingKey(_ r: BackupReading) -> String {
        "\(Int(r.date.timeIntervalSince1970.rounded()))-\(Int((r.reading * 10).rounded()))"
    }

    /// What `incoming` has that `existing` (the phone as it is now) does not. Merging never
    /// changes or removes anything already on the phone: a drive that is on both keeps the
    /// phone's copy, settings stay as they are, and a new vehicle never takes over as default.
    static func newItems(incoming: BackupData, existing: BackupData) -> BackupData {
        var out = BackupData()

        var driveKeys = Set(existing.drives.map { driveKey(start: $0.startDate, end: $0.endDate) })
        for d in incoming.drives where driveKeys.insert(driveKey(start: d.startDate, end: d.endDate)).inserted {
            out.drives.append(d)
        }

        let haveDefault = existing.vehicles.contains { $0.isDefault }
        var vehiclesByName = Dictionary(existing.vehicles.map { (nameKey($0.name), Set($0.readings.map(readingKey))) },
                                        uniquingKeysWith: { a, _ in a })
        var addedNew = false
        for v in incoming.vehicles {
            let key = nameKey(v.name)
            if var known = vehiclesByName[key] {
                let fresh = v.readings.filter { known.insert(readingKey($0)).inserted }
                vehiclesByName[key] = known
                if !fresh.isEmpty {
                    var copy = v
                    copy.readings = fresh
                    out.vehicles.append(copy)
                }
            } else {
                var copy = v
                if haveDefault || addedNew { copy.isDefault = false }
                if copy.isDefault { addedNew = true }
                vehiclesByName[key] = Set(v.readings.map(readingKey))
                out.vehicles.append(copy)
            }
        }

        var purposes = Set(existing.purposes.map { nameKey($0.name) })
        out.purposes = incoming.purposes.filter { purposes.insert(nameKey($0.name)).inserted }
        var places = Set(existing.places.map(placeKey))
        out.places = incoming.places.filter { places.insert(placeKey($0)).inserted }
        var clients = Set(existing.clients.map(nameKey))
        out.clients = incoming.clients.filter { clients.insert(nameKey($0)).inserted }
        return out
    }
}

enum BackupNaming {
    static let prefix = "Glovebox backup "
    static let suffix = ".zip"

    static func dateText(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func fileName(for date: Date, calendar: Calendar = .current) -> String {
        prefix + dateText(date, calendar: calendar) + suffix
    }

    /// Only names this app writes ("Glovebox backup 2026-12-16.zip") count; nothing else in a folder is touched.
    static func isBackupName(_ name: String) -> Bool {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return false }
        let mid = Array(name.dropFirst(prefix.count).dropLast(suffix.count))
        guard mid.count == 10 else { return false }
        for (i, ch) in mid.enumerated() {
            if i == 4 || i == 7 { if ch != "-" { return false } } else if !ch.isASCII || !ch.isNumber { return false }
        }
        return true
    }

    /// Old automatic backups to delete so that only the newest `keep` remain.
    static func namesToPrune(existing: [String], keep: Int) -> [String] {
        let mine = existing.filter(isBackupName).sorted(by: >)
        return Array(mine.dropFirst(max(1, keep)))
    }
}

enum BackupFrequency: String, CaseIterable, Identifiable {
    case off, weekly, monthly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .weekly: return "Every week"
        case .monthly: return "Every month"
        }
    }

    /// Whether an automatic backup should be made now. Never backed up yet counts as due.
    func isDue(last: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard self != .off else { return false }
        guard let last else { return true }
        if last > now { return false }
        switch self {
        case .off: return false
        case .weekly:
            let a = calendar.startOfDay(for: last), b = calendar.startOfDay(for: now)
            return (calendar.dateComponents([.day], from: a, to: b).day ?? 0) >= 7
        case .monthly:
            let l = calendar.dateComponents([.year, .month], from: last)
            let n = calendar.dateComponents([.year, .month], from: now)
            return (n.year ?? 0, n.month ?? 0) != (l.year ?? 0, l.month ?? 0)
        }
    }
}
