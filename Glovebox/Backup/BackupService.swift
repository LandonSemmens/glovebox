import Foundation
import SwiftData
import UIKit

/// Reads the database into a `BackupData` and writes one back (merge or replace). The file
/// format, version check and merge rules are in `GloveboxCore/Backup.swift`.
@MainActor
enum BackupService {
    /// The settings a backup carries. Folder bookmarks are left out on purpose (they only work on this phone).
    static let settingKeys: [String] = [
        SortSettings.suggestKey, SortSettings.autoKey, SortSettings.routesKey, SortSettings.calendarKey,
        SortSettings.workOnKey, SortSettings.workDaysKey, SortSettings.workStartKey, SortSettings.workEndKey,
        SortSettings.workPersonalKey, LiveDriveSetting.key, Notify.enabledKey,
        ReportAutoSaver.scopeKey, ReportAutoSaver.enabledKey, "reportPreset", AutoBackup.frequencyKey,
    ]

    static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    // MARK: Read

    static func snapshot(_ ctx: ModelContext, withSettings: Bool = true) -> BackupData {
        var out = BackupData()
        let vehicles = (try? ctx.fetch(FetchDescriptor<Vehicle>(sortBy: [SortDescriptor(\.name)]))) ?? []
        out.vehicles = vehicles.map { v in
            BackupVehicle(name: v.name, isDefault: v.isDefault, startOdometer: v.startOdometer,
                          readings: v.readings.sorted { $0.date < $1.date }
                              .map { BackupReading(date: $0.date, reading: $0.reading, photoFile: $0.photoFile) })
        }
        let purposes = (try? ctx.fetch(FetchDescriptor<Purpose>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        out.purposes = purposes.map {
            BackupPurpose(name: $0.name, classification: $0.classificationRaw, sortOrder: $0.sortOrder, isBuiltIn: $0.isBuiltIn)
        }
        let places = (try? ctx.fetch(FetchDescriptor<Place>(sortBy: [SortDescriptor(\.name)]))) ?? []
        out.places = places.map {
            BackupPlace(name: $0.name, address: $0.address, latitude: $0.latitude, longitude: $0.longitude, radius: $0.radius,
                        classification: $0.classificationRaw, purposeName: $0.purposeName, clientName: $0.clientName)
        }
        out.clients = ((try? ctx.fetch(FetchDescriptor<Client>(sortBy: [SortDescriptor(\.name)]))) ?? []).map(\.name)
        let drives = (try? ctx.fetch(FetchDescriptor<Drive>(sortBy: [SortDescriptor(\.startDate)]))) ?? []
        out.drives = drives.map { d in
            BackupDrive(startDate: d.startDate, endDate: d.endDate, startName: d.startName, endName: d.endName,
                        miles: d.miles, classification: d.classificationRaw, notes: d.notes, parking: d.parking,
                        tolls: d.tolls, isManual: d.isManual, isSample: d.isSample, deletedAt: d.deletedAt,
                        roundTrip: d.roundTrip, suggestedClassification: d.suggestedClassificationRaw,
                        suggestedPurposeName: d.suggestedPurposeName, suggestedClientName: d.suggestedClientName,
                        suggestionReason: d.suggestionReason, suggestionConfidence: d.suggestionConfidence,
                        autoSorted: d.autoSorted, purpose: d.purpose?.name, vehicle: d.vehicle?.name,
                        client: d.client?.name, startPlace: d.startPlace?.name, endPlace: d.endPlace?.name,
                        route: d.route.map { BackupRoute(coordinates: $0.coordinates, times: $0.times) },
                        expenses: d.expenses.sorted { $0.date < $1.date }.map {
                            BackupExpense(kind: $0.kindRaw, amount: $0.amount, date: $0.date, note: $0.note,
                                          receiptFile: $0.receiptFile)
                        })
        }
        if withSettings { out.settings = currentSettings() }
        return out
    }

    private static func currentSettings() -> [String: BackupSetting] {
        var out: [String: BackupSetting] = [:]
        for key in settingKeys {
            guard let value = UserDefaults.standard.object(forKey: key) else { continue }
            if let n = value as? NSNumber {
                if CFGetTypeID(n) == CFBooleanGetTypeID() { out[key] = .bool(n.boolValue) }
                else if n.doubleValue == n.doubleValue.rounded(), abs(n.doubleValue) < 1e9 { out[key] = .int(n.intValue) }
                else { out[key] = .double(n.doubleValue) }
            } else if let s = value as? String {
                out[key] = .string(s)
            }
        }
        return out
    }

    /// The whole backup as one zip file's bytes, and what is in it.
    static func makeFile(_ ctx: ModelContext) async throws -> (data: Data, counts: BackupCounts) {
        let data = snapshot(ctx)
        let folder = PhotoStore.folder
        let names = data.photoFiles
        let version = appVersion
        let file = try await Task.detached(priority: .userInitiated) { () -> Data in
            var photos: [String: Data] = [:]
            for n in names {
                if let d = try? Data(contentsOf: folder.appendingPathComponent(n)) { photos[n] = d }
            }
            return try BackupCodec.pack(data: data, photos: photos, createdAt: Date(), app: version)
        }.value
        return (file, BackupCounts(data))
    }

    // MARK: Write

    /// Opens a file's bytes off the main thread.
    static func open(_ file: Data) async throws -> BackupPackage {
        try await Task.detached(priority: .userInitiated) { try BackupCodec.unpack(file) }.value
    }

    /// What a merge would add, for the confirmation text.
    static func newDrivesCount(_ pkg: BackupPackage, _ ctx: ModelContext) -> Int {
        BackupMerge.newItems(incoming: pkg.data, existing: snapshot(ctx, withSettings: false)).drives.count
    }

    /// Puts a backup into the database. Merge adds what is missing; replace clears this phone first.
    /// Returns how many drives were added.
    @discardableResult
    static func restore(_ pkg: BackupPackage, replace: Bool, in ctx: ModelContext) -> Int {
        if replace { wipe(ctx) }
        let add = BackupMerge.newItems(incoming: pkg.data, existing: snapshot(ctx, withSettings: false))

        var purposes: [String: Purpose] = [:]
        for p in (try? ctx.fetch(FetchDescriptor<Purpose>())) ?? [] { purposes[BackupMerge.nameKey(p.name)] = p }
        var vehicles: [String: Vehicle] = [:]
        for v in (try? ctx.fetch(FetchDescriptor<Vehicle>())) ?? [] { vehicles[BackupMerge.nameKey(v.name)] = v }
        var places: [String: Place] = [:]
        for p in (try? ctx.fetch(FetchDescriptor<Place>())) ?? [] where places[BackupMerge.nameKey(p.name)] == nil {
            places[BackupMerge.nameKey(p.name)] = p
        }
        var clients: [String: Client] = [:]
        for c in (try? ctx.fetch(FetchDescriptor<Client>())) ?? [] { clients[BackupMerge.nameKey(c.name)] = c }

        for bp in add.purposes {
            let p = Purpose(name: bp.name, classification: Classification(rawValue: bp.classification) ?? .business,
                            sortOrder: bp.sortOrder, isBuiltIn: bp.isBuiltIn)
            ctx.insert(p)
            purposes[BackupMerge.nameKey(bp.name)] = p
        }
        for bp in add.places {
            let p = Place(name: bp.name, address: bp.address, latitude: bp.latitude, longitude: bp.longitude, radius: bp.radius)
            p.classificationRaw = bp.classification
            p.purposeName = bp.purposeName
            p.clientName = bp.clientName
            ctx.insert(p)
            if places[BackupMerge.nameKey(bp.name)] == nil { places[BackupMerge.nameKey(bp.name)] = p }
        }
        for name in add.clients {
            let c = Client(name: name)
            ctx.insert(c)
            clients[BackupMerge.nameKey(name)] = c
        }
        for bv in add.vehicles {
            let key = BackupMerge.nameKey(bv.name)
            let v: Vehicle
            if let known = vehicles[key] {
                v = known
            } else {
                v = Vehicle(name: bv.name, isDefault: bv.isDefault, startOdometer: bv.startOdometer)
                ctx.insert(v)
                vehicles[key] = v
            }
            for br in bv.readings {
                let r = OdometerReading(date: br.date, reading: br.reading, photoFile: br.photoFile)
                ctx.insert(r)
                r.vehicle = v
            }
        }
        for bd in add.drives {
            let d = Drive(startDate: bd.startDate, endDate: bd.endDate, startName: bd.startName, endName: bd.endName, miles: bd.miles)
            d.classificationRaw = bd.classification
            d.notes = bd.notes
            d.parking = bd.parking
            d.tolls = bd.tolls
            d.isManual = bd.isManual
            d.isSample = bd.isSample
            d.deletedAt = bd.deletedAt
            d.roundTrip = bd.roundTrip
            d.suggestedClassificationRaw = bd.suggestedClassification
            d.suggestedPurposeName = bd.suggestedPurposeName
            d.suggestedClientName = bd.suggestedClientName
            d.suggestionReason = bd.suggestionReason
            d.suggestionConfidence = bd.suggestionConfidence
            d.autoSorted = bd.autoSorted
            if let r = bd.route { d.route = Route(coordinates: r.coordinates, times: r.times) }
            ctx.insert(d)
            d.purpose = bd.purpose.flatMap { purposes[BackupMerge.nameKey($0)] }
            d.vehicle = bd.vehicle.flatMap { vehicles[BackupMerge.nameKey($0)] }
            d.client = bd.client.flatMap { clients[BackupMerge.nameKey($0)] }
            d.startPlace = bd.startPlace.flatMap { places[BackupMerge.nameKey($0)] }
            d.endPlace = bd.endPlace.flatMap { places[BackupMerge.nameKey($0)] }
            for be in bd.expenses {
                let e = Expense(kind: ExpenseKind(rawValue: be.kind) ?? .other, amount: be.amount, date: be.date, note: be.note)
                e.receiptFile = be.receiptFile
                ctx.insert(e)
                e.drive = d
            }
        }
        if replace { applySettings(pkg.data.settings) }
        try? ctx.save()

        // Photo files the new records point to (those already on the phone are kept as they are).
        for name in add.photoFiles {
            guard let bytes = pkg.photos[name], let url = PhotoStore.url(name),
                  !FileManager.default.fileExists(atPath: url.path) else { continue }
            try? bytes.write(to: url, options: .atomic)
        }

        Store.bootstrap(ctx)
        EditHistory.shared.clear()
        WidgetSync.refresh(ctx)
        return add.drives.count
    }

    private static func applySettings(_ settings: [String: BackupSetting]) {
        for (key, value) in settings where settingKeys.contains(key) {
            switch value {
            case .bool(let v): UserDefaults.standard.set(v, forKey: key)
            case .int(let v): UserDefaults.standard.set(v, forKey: key)
            case .double(let v): UserDefaults.standard.set(v, forKey: key)
            case .string(let v): UserDefaults.standard.set(v, forKey: key)
            }
        }
    }

    private static func wipe(_ ctx: ModelContext) {
        for d in (try? ctx.fetch(FetchDescriptor<Drive>())) ?? [] { ctx.delete(d) }
        for v in (try? ctx.fetch(FetchDescriptor<Vehicle>())) ?? [] { ctx.delete(v) }
        for p in (try? ctx.fetch(FetchDescriptor<Purpose>())) ?? [] { ctx.delete(p) }
        for p in (try? ctx.fetch(FetchDescriptor<Place>())) ?? [] { ctx.delete(p) }
        for c in (try? ctx.fetch(FetchDescriptor<Client>())) ?? [] { ctx.delete(c) }
        try? ctx.save()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: PhotoStore.folder.path)) ?? []
        for f in files { PhotoStore.delete(f) }
    }
}

/// Backup copies kept in the app's own Documents folder (shown in Files > On My iPhone > Glovebox).
enum BackupFiles {
    static var localFolder: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Glovebox backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A copy made right before a restore replaces everything.
    @discardableResult
    static func saveSafetyCopy(_ data: Data) -> Bool {
        do { try data.write(to: localFolder.appendingPathComponent("Before restore.zip"), options: .atomic); return true }
        catch { return false }
    }

    static func tempFile(_ data: Data, date: Date = .now) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(BackupNaming.fileName(for: date))
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// The optional automatic backup into the Files folder chosen on the Reports screen.
@MainActor
enum AutoBackup {
    static let frequencyKey = "backup.frequency"
    static let lastKey = "backup.last"
    static let statusKey = "backup.status"
    static let keep = 4
    private static var running = false

    static var frequency: BackupFrequency {
        BackupFrequency(rawValue: UserDefaults.standard.string(forKey: frequencyKey) ?? "") ?? .off
    }
    static var last: Date? { UserDefaults.standard.object(forKey: lastKey) as? Date }
    static var status: String { UserDefaults.standard.string(forKey: statusKey) ?? "" }

    /// Called whenever the app comes to the front.
    static func runIfDue(_ ctx: ModelContext, now: Date = .now) {
        guard !running, ReportFolder.isChosen, frequency.isDue(last: last, now: now) else { return }
        Task { await backupNow(ctx, now: now) }
    }

    @discardableResult
    static func backupNow(_ ctx: ModelContext, now: Date = .now) async -> Bool {
        running = true
        defer { running = false }
        do {
            let made = try await BackupService.makeFile(ctx)
            let name = BackupNaming.fileName(for: now)
            try ReportFolder.write([(name: name, data: made.data)])
            let old = BackupNaming.namesToPrune(existing: (try? ReportFolder.listNames()) ?? [], keep: keep)
            if !old.isEmpty { try? ReportFolder.remove(old) }
            UserDefaults.standard.set(now, forKey: lastKey)
            UserDefaults.standard.set("Saved \(name) (\(made.counts.summary))", forKey: statusKey)
            DebugLog.shared.add("Backup saved: \(name)")
            return true
        } catch {
            UserDefaults.standard.set("Could not back up: \(error.localizedDescription) Will try again.", forKey: statusKey)
            DebugLog.shared.add("Backup failed: \(error.localizedDescription)")
            return false
        }
    }
}
