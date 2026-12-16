import Foundation
import SwiftData
import SwiftUI
import UIKit

/// True while a model still lives in the database (not deleted, not detached).
@MainActor
func isAlive(_ m: (any PersistentModel)?) -> Bool {
    guard let m else { return false }
    return m.modelContext != nil && !m.isDeleted
}

@MainActor
private func live<T: PersistentModel>(_ m: T?) -> T? { isAlive(m) ? m : nil }

/// Everything about a drive that an edit can change, so undo can put it back.
@MainActor
struct DriveState {
    var startDate: Date
    var endDate: Date
    var startName: String
    var endName: String
    var miles: Double
    var classificationRaw: String
    var notes: String
    var parking: Double
    var tolls: Double
    var isManual: Bool
    var isSample: Bool
    var deletedAt: Date?
    var roundTrip: Bool
    var suggestedClassificationRaw: String
    var suggestedPurposeName: String
    var suggestedClientName: String
    var suggestionReason: String
    var suggestionConfidence: Double
    var autoSorted: Bool
    var purpose: Purpose?
    var vehicle: Vehicle?
    var client: Client?
    var startPlace: Place?
    var endPlace: Place?
    /// nil when the drive had no route.
    var coordinates: [Double]?
    var times: [Double]
    var expenses: [Expense]

    init(_ d: Drive) {
        startDate = d.startDate; endDate = d.endDate; startName = d.startName; endName = d.endName
        miles = d.miles; classificationRaw = d.classificationRaw; notes = d.notes
        parking = d.parking; tolls = d.tolls; isManual = d.isManual; isSample = d.isSample
        deletedAt = d.deletedAt; roundTrip = d.roundTrip
        suggestedClassificationRaw = d.suggestedClassificationRaw; suggestedPurposeName = d.suggestedPurposeName
        suggestedClientName = d.suggestedClientName; suggestionReason = d.suggestionReason
        suggestionConfidence = d.suggestionConfidence; autoSorted = d.autoSorted
        purpose = d.purpose; vehicle = d.vehicle; client = d.client; startPlace = d.startPlace; endPlace = d.endPlace
        coordinates = d.route?.coordinates; times = d.route?.times ?? []
        expenses = d.expenses
    }

    func apply(to d: Drive, _ ctx: ModelContext) {
        d.startDate = startDate; d.endDate = endDate; d.startName = startName; d.endName = endName
        d.miles = miles; d.classificationRaw = classificationRaw; d.notes = notes
        d.parking = parking; d.tolls = tolls; d.isManual = isManual; d.isSample = isSample
        d.deletedAt = deletedAt; d.roundTrip = roundTrip
        d.suggestedClassificationRaw = suggestedClassificationRaw; d.suggestedPurposeName = suggestedPurposeName
        d.suggestedClientName = suggestedClientName; d.suggestionReason = suggestionReason
        d.suggestionConfidence = suggestionConfidence; d.autoSorted = autoSorted
        d.purpose = live(purpose); d.vehicle = live(vehicle); d.client = live(client)
        d.startPlace = live(startPlace); d.endPlace = live(endPlace)
        if let coordinates {
            if let r = d.route {
                r.coordinates = coordinates; r.times = times
            } else {
                d.route = Route(coordinates: coordinates, times: times)
            }
        } else if let r = d.route {
            d.route = nil
            ctx.delete(r)
        }
        // Expenses that were on this drive come back to it (they may have moved in a join).
        for e in expenses where isAlive(e) && e.drive !== d { e.drive = d }
    }
}

/// What one undo needs: drives to put back as they were, drives the edit deleted (made again),
/// and drives the edit created (deleted again).
@MainActor
struct UndoEntry {
    var restore: [(drive: Drive, state: DriveState)] = []
    var recreate: [(old: Drive, state: DriveState)] = []
    var remove: [Drive] = []

    /// Call before changing anything.
    static func before(_ drives: [Drive], removing: [Drive] = []) -> UndoEntry {
        UndoEntry(restore: drives.map { (drive: $0, state: DriveState($0)) },
                  recreate: removing.map { (old: $0, state: DriveState($0)) })
    }
}

/// The in-memory undo history (last 20 edits) and the banner that offers Undo after each one.
@MainActor
@Observable
final class EditHistory {
    static let shared = EditHistory()

    struct Banner: Equatable {
        var id = UUID()
        var text: String
        var offersUndo: Bool
    }

    private var stack = UndoStack<UndoEntry>(limit: 20)
    var banner: Banner?

    var canUndo: Bool { !stack.isEmpty }
    var undoLabel: String? { stack.topLabel }

    func push(_ label: String, _ entry: UndoEntry) {
        stack.push(label, entry)
        show(label, offersUndo: true)
    }

    /// Records an edit made by `change` to `drives`.
    func perform(_ label: String, _ drives: [Drive], _ change: () -> Void) {
        let entry = UndoEntry.before(drives)
        change()
        push(label, entry)
    }

    /// After drives are deleted for good (Trash, sample removal) old entries can't be trusted.
    func clear() {
        stack.clear()
        banner = nil
    }

    func undo(_ ctx: ModelContext) {
        guard let top = stack.pop() else { return }
        let label = top.label, e = top.entry
        let keeper = e.restore.first { isAlive($0.drive) }?.drive

        // Drives the edit created go away; anything added to them since moves to the kept drive.
        for d in e.remove where isAlive(d) {
            let moved = d.expenses
            d.expenses.removeAll()
            for x in moved { x.drive = keeper }
        }
        try? ctx.save()
        for d in e.remove where isAlive(d) { ctx.delete(d) }

        for (d, s) in e.restore where isAlive(d) { s.apply(to: d, ctx) }

        for (old, s) in e.recreate {
            let d = Drive(startDate: s.startDate, endDate: s.endDate, startName: s.startName, endName: s.endName, miles: s.miles)
            ctx.insert(d)
            s.apply(to: d, ctx)
            // Older entries that mention the deleted drive now mean the new one.
            stack.update { entry in
                for i in entry.restore.indices where entry.restore[i].drive === old { entry.restore[i].drive = d }
                for i in entry.recreate.indices where entry.recreate[i].old === old { entry.recreate[i].old = d }
                for i in entry.remove.indices where entry.remove[i] === old { entry.remove[i] = d }
            }
        }
        try? ctx.save()
        WidgetSync.refresh(ctx)
        show("Undone: \(label)", offersUndo: false)
    }

    private func show(_ text: String, offersUndo: Bool) {
        let b = Banner(text: text, offersUndo: offersUndo)
        if UIAccessibility.isReduceMotionEnabled { banner = b } else { withAnimation(.snappy) { banner = b } }
        Task {
            try? await Task.sleep(for: .seconds(offersUndo ? 6 : 2.5))
            if banner?.id == b.id {
                if UIAccessibility.isReduceMotionEnabled { banner = nil } else { withAnimation(.snappy) { banner = nil } }
            }
        }
    }
}

/// Split, join, move a start or end point. Each change is saved at once, recorded for undo,
/// and followed by the same upkeep as a new drive: widget snapshot, end names, suggestions.
@MainActor
enum DriveEdits {
    static func track(_ d: Drive) -> [GeoPoint] {
        Track.points(coordinates: d.route?.coordinates ?? [], times: d.route?.times ?? [],
                     start: d.startDate, end: d.endDate)
    }

    static func setRoute(_ d: Drive, _ points: [GeoPoint]) {
        let c = Geo.flatten(points), t = Track.times(points)
        if let r = d.route { r.coordinates = c; r.times = t } else { d.route = Route(coordinates: c, times: t) }
    }

    /// Splitting needs a route of 3 or more points; a round trip's doubled miles can't be shared out.
    static func canSplit(_ d: Drive) -> Bool { (d.route?.coordinates.count ?? 0) >= 6 && !d.roundTrip }
    static func canMove(_ d: Drive) -> Bool { (d.route?.coordinates.count ?? 0) >= 4 }

    /// After an edit: re-name ends that were cleared, and look again at unsorted drives
    /// (their ends changed, so an old suggestion may be wrong).
    private static func upkeep(_ drives: [Drive], _ ctx: ModelContext) {
        for d in drives where d.classification == .unsorted { d.clearSuggestion() }
        try? ctx.save()
        WidgetSync.refresh(ctx)
        Task {
            for d in drives where isAlive(d) {
                await DriveSaver.nameEnds(d)
                if isAlive(d), d.classification == .unsorted { await DriveSorter.run(d, ctx) }
            }
        }
    }

    // MARK: Split

    @discardableResult
    static func split(_ d: Drive, endFirst: Int, startSecond: Int, _ ctx: ModelContext) -> Drive? {
        guard canSplit(d), let r = DriveSplit.split(track(d), miles: d.miles, endFirst: endFirst, startSecond: startSecond) else { return nil }
        var entry = UndoEntry.before([d])

        let second = Drive(startDate: r.secondStart, endDate: max(d.endDate, r.secondStart), startName: "",
                           endName: d.endName, miles: r.secondMiles)
        second.classificationRaw = d.classificationRaw
        second.purpose = d.purpose
        second.vehicle = d.vehicle
        second.client = d.client
        second.notes = d.notes
        second.isManual = d.isManual
        second.isSample = d.isSample
        second.autoSorted = d.autoSorted
        second.suggestionReason = d.autoSorted ? d.suggestionReason : ""
        second.endPlace = d.endPlace
        ctx.insert(second)
        setRoute(second, r.second)

        d.endDate = r.firstEnd
        d.endName = ""
        d.endPlace = nil
        d.miles = r.firstMiles
        setRoute(d, r.first)

        entry.remove = [second]
        EditHistory.shared.push("Split drive", entry)
        upkeep([d, second], ctx)
        return second
    }

    // MARK: Join

    @discardableResult
    static func join(_ drives: [Drive], _ ctx: ModelContext) -> Drive? {
        let sorted = drives.sorted { $0.startDate == $1.startDate ? $0.endDate < $1.endDate : $0.startDate < $1.startDate }
        guard sorted.count >= 2, let keep = sorted.first, let last = sorted.last else { return nil }
        let parts = sorted.map { d in
            JoinPart(start: d.startDate, end: d.endDate, miles: d.miles, points: canMove(d) ? track(d) : [])
        }
        guard let j = DriveJoin.join(parts) else { return nil }
        let others = Array(sorted.dropFirst())
        let entry = UndoEntry.before([keep], removing: others)

        keep.endDate = j.end
        keep.miles = j.miles
        keep.endName = last.endName
        keep.endPlace = last.endPlace
        keep.roundTrip = false
        if j.points.count >= 2 { setRoute(keep, j.points) }
        if Set(sorted.map(\.classificationRaw)).count > 1 {
            // Business joined with personal: let the person decide.
            keep.classification = .unsorted
            keep.purpose = nil
            keep.autoSorted = false
        } else if keep.purpose == nil {
            keep.purpose = sorted.compactMap(\.purpose).first
        }
        keep.client = keep.client ?? sorted.compactMap(\.client).first
        keep.vehicle = keep.vehicle ?? sorted.compactMap(\.vehicle).first
        var seen = Set<String>()
        keep.notes = sorted.map(\.notes).filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: "; ")
        keep.isManual = sorted.allSatisfy(\.isManual)
        keep.isSample = sorted.allSatisfy(\.isSample)
        keep.parking = sorted.map(\.parking).reduce(0, +)
        keep.tolls = sorted.map(\.tolls).reduce(0, +)

        for o in others {
            let moved = o.expenses
            o.expenses.removeAll()
            for x in moved { x.drive = keep }
        }
        try? ctx.save()
        for o in others { ctx.delete(o) }

        EditHistory.shared.push("Joined \(sorted.count) drives", entry)
        upkeep([keep], ctx)
        return keep
    }

    /// The drive that starts next after this one (trash left out), for "Join with next drive".
    static func next(after d: Drive, _ ctx: ModelContext) -> Drive? {
        let start = d.startDate
        var fd = FetchDescriptor<Drive>(predicate: #Predicate { $0.deletedAt == nil && $0.startDate > start },
                                        sortBy: [SortDescriptor(\.startDate)])
        fd.fetchLimit = 1
        return (try? ctx.fetch(fd))?.first
    }

    // MARK: Move a start or end point

    /// The move a map pin at (lat, lon) would make. A round trip's miles are doubled, so the
    /// change is worked out on one way and doubled back.
    static func preview(_ d: Drive, _ which: Endpoint, lat: Double, lon: Double, points: [GeoPoint]) -> EndpointMove? {
        let oneWay = d.roundTrip ? d.miles / 2 : d.miles
        guard var m = EndpointEditor.move(points, which, lat: lat, lon: lon, miles: oneWay) else { return nil }
        if d.roundTrip { m.miles *= 2 }
        return m
    }

    static func moveEndpoint(_ d: Drive, _ which: Endpoint, lat: Double, lon: Double, _ ctx: ModelContext) {
        guard canMove(d), let m = preview(d, which, lat: lat, lon: lon, points: track(d)) else { return }
        let entry = UndoEntry.before([d])
        setRoute(d, m.points)
        d.miles = m.miles
        if which == .end { d.endName = ""; d.endPlace = nil } else { d.startName = ""; d.startPlace = nil }
        EditHistory.shared.push(which == .end ? "Moved the end" : "Moved the start", entry)
        upkeep([d], ctx)
    }
}
