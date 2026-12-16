import Foundation
import SwiftData

enum Store {
    static let builtInPurposes: [(String, Classification)] = [
        ("Business", .business), ("Between Offices", .business), ("Customer Visit", .business),
        ("Meeting", .business), ("Errand/Supplies", .business), ("Meal/Entertain", .business),
        ("Temporary Site", .business), ("Airport/Travel", .business),
        ("Personal", .personal), ("Commute", .personal), ("Medical", .personal),
        ("Charity", .personal), ("Moving", .personal),
    ]

    /// Runs at launch: first-run defaults and the 30-day trash purge.
    static func bootstrap(_ ctx: ModelContext) {
        let purposeCount = (try? ctx.fetchCount(FetchDescriptor<Purpose>())) ?? 0
        if purposeCount == 0 {
            for (i, p) in builtInPurposes.enumerated() {
                ctx.insert(Purpose(name: p.0, classification: p.1, sortOrder: i, isBuiltIn: true))
            }
        }
        if ((try? ctx.fetchCount(FetchDescriptor<Vehicle>())) ?? 0) == 0 {
            ctx.insert(Vehicle(name: "My car", isDefault: true))
        }
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        let old = (try? ctx.fetch(FetchDescriptor<Drive>(predicate: #Predicate { $0.deletedAt != nil }))) ?? []
        for d in old where (d.deletedAt ?? .now) < cutoff { ctx.delete(d) }
        migrateExtras(ctx)
        try? ctx.save()
        PhotoStore.removeOrphans(ctx)
        WidgetSync.refresh(ctx)
    }

    /// Phase 1 kept parking and tolls as two plain numbers on a drive. Since Phase 7 they are
    /// expenses (with receipts); move any old amounts over once. Totals stay the same.
    static func migrateExtras(_ ctx: ModelContext) {
        let fd = FetchDescriptor<Drive>(predicate: #Predicate { $0.parking > 0 || $0.tolls > 0 })
        for d in (try? ctx.fetch(fd)) ?? [] {
            if d.parking > 0 {
                let e = Expense(kind: .parking, amount: d.parking, date: d.endDate)
                ctx.insert(e)
                e.drive = d
                d.parking = 0
            }
            if d.tolls > 0 {
                let e = Expense(kind: .toll, amount: d.tolls, date: d.endDate)
                ctx.insert(e)
                e.drive = d
                d.tolls = 0
            }
        }
    }

    /// Sets business/personal and the matching default purpose ("Business" / "Personal").
    static func sort(_ drive: Drive, as c: Classification, in ctx: ModelContext) {
        drive.clearSuggestion()
        drive.classification = c
        let name = c == .business ? "Business" : "Personal"
        let all = (try? ctx.fetch(FetchDescriptor<Purpose>())) ?? []
        if drive.purpose == nil || drive.purpose?.classification != c {
            drive.purpose = all.first { $0.name == name && $0.isBuiltIn }
        }
        try? ctx.save()
        WidgetSync.refresh(ctx)
    }

    /// The client with this name, made if it is new.
    static func client(named name: String, in ctx: ModelContext) -> Client? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        let all = (try? ctx.fetch(FetchDescriptor<Client>())) ?? []
        if let c = all.first(where: { $0.name.caseInsensitiveCompare(n) == .orderedSame }) { return c }
        let c = Client(name: n)
        ctx.insert(c)
        return c
    }

    /// Sorts a drive as business or personal with a named purpose and client (used by suggestions).
    /// A purpose name that no longer exists falls back to the plain Business / Personal purpose.
    static func apply(_ drive: Drive, kind c: Classification, purposeName: String, clientName: String, in ctx: ModelContext) {
        let all = (try? ctx.fetch(FetchDescriptor<Purpose>())) ?? []
        let plain = c == .business ? "Business" : "Personal"
        drive.classification = c
        drive.purpose = all.first { $0.name == purposeName && $0.classification == c }
            ?? all.first { $0.name == plain && $0.isBuiltIn }
        if !clientName.isEmpty, let client = client(named: clientName, in: ctx) { drive.client = client }
    }

    /// One tap on a suggestion: apply it and forget the proposal.
    static func accept(_ drive: Drive, in ctx: ModelContext) {
        guard drive.hasSuggestion, let kind = Classification(rawValue: drive.suggestedClassificationRaw), kind != .unsorted else { return }
        apply(drive, kind: kind, purposeName: drive.suggestedPurposeName, clientName: drive.suggestedClientName, in: ctx)
        drive.clearSuggestion()
        try? ctx.save()
        WidgetSync.refresh(ctx)
    }

    static func trash(_ drive: Drive, in ctx: ModelContext) {
        drive.deletedAt = .now
        try? ctx.save()
        WidgetSync.refresh(ctx)
    }

    static func loadSamples(_ ctx: ModelContext) {
        let purposes = (try? ctx.fetch(FetchDescriptor<Purpose>())) ?? []
        let vehicle = (try? ctx.fetch(FetchDescriptor<Vehicle>()))?.first
        func purpose(_ n: String) -> Purpose? { purposes.first { $0.name == n } }
        let spots = ["Home", "Office", "Smith & Co", "Target", "Gym", "Airport", "Clinic", "Harbor Rd Job Site", "Coffee shop", "Bank"]
        let calendar = Calendar.current
        var seed: UInt64 = 42
        func rnd(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        for day in 0..<21 {
            guard let base = calendar.date(byAdding: .day, value: -day, to: .now) else { continue }
            for k in 0..<(1 + rnd(3)) {
                let hour = 7 + k * 4 + rnd(3)
                guard let start = calendar.date(bySettingHour: hour, minute: rnd(60), second: 0, of: base) else { continue }
                if start > .now { continue }
                let from = spots[rnd(spots.count)]
                var to = spots[rnd(spots.count)]
                if to == from { to = "Home" }
                let miles = Double(15 + rnd(300)) / 10
                let d = Drive(startDate: start, endDate: start.addingTimeInterval(miles / 30 * 3600),
                              startName: from, endName: to, miles: miles)
                d.isSample = true
                d.vehicle = vehicle
                switch rnd(4) {
                case 0: d.classification = .business; d.purpose = purpose("Customer Visit")
                case 1: d.classification = .business; d.purpose = purpose("Business")
                case 2: d.classification = .personal; d.purpose = purpose("Personal")
                default: break // stays unsorted
                }
                ctx.insert(d)
            }
        }
        try? ctx.save()
        WidgetSync.refresh(ctx)
    }

    static func removeSamples(_ ctx: ModelContext) {
        let all = (try? ctx.fetch(FetchDescriptor<Drive>(predicate: #Predicate { $0.isSample }))) ?? []
        for d in all { ctx.delete(d) }
        try? ctx.save()
        WidgetSync.refresh(ctx)
    }
}
