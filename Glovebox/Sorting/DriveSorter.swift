import Foundation
import SwiftData

/// Gathers what the rules need from the database and the calendar, asks `SortEngine`
/// (GloveboxCore) for a suggestion, and writes it onto the drive. A suggestion leaves the
/// drive Unsorted, so To sort, the tab badge and the widgets still count it until it is
/// confirmed; with auto-sort on, a high-confidence rule sorts it right away.
@MainActor
enum DriveSorter {
    static func endpoints(of d: Drive) -> Endpoints {
        Endpoints(route: d.route?.coordinates ?? [], startName: d.startName, endName: d.endName)
    }

    /// Named places as plain values; `id` is the index in `places`.
    static func spots(_ places: [Place]) -> [NamedSpot] {
        places.enumerated().compactMap { i, p in
            guard !(p.latitude == 0 && p.longitude == 0) else { return nil }
            return NamedSpot(id: i, name: p.name, lat: p.latitude, lon: p.longitude, radius: p.radius,
                             kind: LogKind(raw: p.classificationRaw), purpose: p.purposeName, client: p.clientName)
        }
    }

    // MARK: Named places on drive ends

    /// A drive that starts or ends inside a named place shows the place's name there.
    @discardableResult
    static func labelPlaces(_ d: Drive, places: [Place]) -> Bool {
        guard !places.isEmpty, let c = d.route?.coordinates, c.count >= 4 else { return false }
        let all = spots(places)
        var changed = false
        if let s = PlaceMatcher.match(lat: c[0], lon: c[1], in: all) {
            let p = places[s.id]
            if d.startPlace !== p || d.startName != p.name { d.startPlace = p; d.startName = p.name; changed = true }
        }
        if let s = PlaceMatcher.match(lat: c[c.count - 2], lon: c[c.count - 1], in: all) {
            let p = places[s.id]
            if d.endPlace !== p || d.endName != p.name { d.endPlace = p; d.endName = p.name; changed = true }
        }
        return changed
    }

    /// After a place is added or changed: rename the drive ends it covers, then look again at To sort.
    static func placesChanged(_ ctx: ModelContext) async {
        let places = (try? ctx.fetch(FetchDescriptor<Place>())) ?? []
        let drives = (try? ctx.fetch(FetchDescriptor<Drive>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        for d in drives { labelPlaces(d, places: places) }
        try? ctx.save()
        WidgetSync.refresh(ctx)
        _ = await recheckAll(ctx)
    }

    // MARK: Suggestions

    /// Drives the person sorted by hand, newest first. Drives the rules sorted on their own are
    /// left out so a wrong guess can never teach the rules to repeat it.
    static func history(_ ctx: ModelContext, includeSamples: Bool) -> [HistoryDrive] {
        var fd = FetchDescriptor<Drive>(
            predicate: #Predicate { $0.deletedAt == nil && $0.classificationRaw != "unsorted" },
            sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        fd.fetchLimit = 600
        return ((try? ctx.fetch(fd)) ?? [])
            .filter { !$0.autoSorted && (includeSamples || !$0.isSample) }
            .map { HistoryDrive(endpoints: endpoints(of: $0), kind: LogKind(raw: $0.classificationRaw),
                                purpose: $0.purpose?.name ?? "", client: $0.client?.name ?? "", miles: $0.miles) }
    }

    /// Looks at one unsorted drive and records the answer on it.
    static func run(_ d: Drive, _ ctx: ModelContext) async {
        guard SortSettings.suggestionsOn, d.classification == .unsorted, d.deletedAt == nil else { return }
        var sc = SortContext()
        sc.spots = spots((try? ctx.fetch(FetchDescriptor<Place>())) ?? [])
        sc.useRoutes = SortSettings.routesOn
        if sc.useRoutes { sc.history = history(ctx, includeSamples: d.isSample) }
        sc.clientNames = ((try? ctx.fetch(FetchDescriptor<Client>())) ?? []).map(\.name)
        sc.schedule = SortSettings.schedule
        if SortSettings.calendarOn, CalendarSource.shared.isAuthorized {
            sc.events = await CalendarSource.shared.events(from: d.startDate.addingTimeInterval(-3 * 3600),
                                                           to: d.endDate.addingTimeInterval(3 * 3600))
        }
        // The drive may have been sorted or deleted while the calendar was read.
        guard d.modelContext != nil, d.classification == .unsorted, d.deletedAt == nil else { return }
        let facts = DriveFacts(endpoints: endpoints(of: d), start: d.startDate, end: d.endDate)
        record(SortEngine.suggest(for: facts, sc), on: d, ctx)
    }

    static func record(_ s: SortSuggestion?, on d: Drive, _ ctx: ModelContext) {
        guard let s, let kind = Classification(rawValue: s.kind.rawValue), kind != .unsorted else {
            if d.suggestionConfidence != 0 || !d.suggestionReason.isEmpty { d.clearSuggestion() }
            try? ctx.save()
            return
        }
        d.suggestedClassificationRaw = kind.rawValue
        d.suggestedPurposeName = s.purpose
        d.suggestedClientName = s.client
        d.suggestionReason = s.reason
        d.suggestionConfidence = s.confidence
        d.autoSorted = false
        if SortSettings.autoSortOn, s.autoSortable {
            Store.apply(d, kind: kind, purposeName: s.purpose, clientName: s.client, in: ctx)
            d.suggestedClassificationRaw = ""
            d.suggestedPurposeName = ""
            d.suggestedClientName = ""
            d.autoSorted = true
        }
        try? ctx.save()
        WidgetSync.refresh(ctx)
    }

    /// Drives that came in without a look yet (the newest 30, unsorted, no reason recorded).
    static func runPending(_ ctx: ModelContext) async {
        guard SortSettings.suggestionsOn else { return }
        var fd = FetchDescriptor<Drive>(
            predicate: #Predicate { $0.deletedAt == nil && $0.classificationRaw == "unsorted" && $0.suggestionReason == "" },
            sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        fd.fetchLimit = 30
        for d in (try? ctx.fetch(fd)) ?? [] { await run(d, ctx) }
    }

    /// Settings button: look again at every unsorted drive. Returns how many now carry a suggestion.
    @discardableResult
    static func recheckAll(_ ctx: ModelContext) async -> Int {
        guard SortSettings.suggestionsOn else { return 0 }
        var fd = FetchDescriptor<Drive>(
            predicate: #Predicate { $0.deletedAt == nil && $0.classificationRaw == "unsorted" },
            sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        fd.fetchLimit = 200
        let drives = (try? ctx.fetch(fd)) ?? []
        for d in drives { await run(d, ctx) }
        return drives.filter { $0.hasSuggestion }.count
    }
}
