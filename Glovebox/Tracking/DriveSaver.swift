import Foundation
import CoreLocation
import SwiftData

/// Turns a finished trip into a Drive with its Route, and names its ends.
enum DriveSaver {
    @MainActor
    @discardableResult
    static func save(_ trip: FinishedTrip, in ctx: ModelContext) -> Drive {
        let drive = Drive(startDate: trip.start, endDate: trip.end, startName: "", endName: "",
                          miles: Geo.miles(fromMeters: trip.meters))
        let kept = Geo.simplify(trip.points, tolerance: 6)
        drive.route = Route(coordinates: Geo.flatten(kept), times: Track.times(kept))
        let vehicles = (try? ctx.fetch(FetchDescriptor<Vehicle>())) ?? []
        drive.vehicle = vehicles.first { $0.isDefault } ?? vehicles.first
        ctx.insert(drive)
        try? ctx.save()
        WidgetSync.refresh(ctx)
        Task {
            await nameEnds(drive)
            await DriveSorter.run(drive, ctx)
        }
        return drive
    }

    @MainActor
    static func nameEnds(_ drive: Drive) async {
        guard let c = drive.route?.coordinates, c.count >= 4 else { return }
        // A named place beats a street address.
        if let ctx = drive.modelContext {
            DriveSorter.labelPlaces(drive, places: (try? ctx.fetch(FetchDescriptor<Place>())) ?? [])
        }
        if drive.startName.isEmpty, let n = await placeName(c[0], c[1]) { drive.startName = n }
        if drive.endName.isEmpty, let n = await placeName(c[c.count - 2], c[c.count - 1]) { drive.endName = n }
        try? drive.modelContext?.save()
        if let ctx = drive.modelContext { WidgetSync.refresh(ctx) }
    }

    /// Geocoding can fail in the background or offline; retry when the app opens.
    @MainActor
    static func fillMissingNames(_ ctx: ModelContext) async {
        var fd = FetchDescriptor<Drive>(predicate: #Predicate {
            !$0.isManual && !$0.isSample && $0.deletedAt == nil && ($0.startName == "" || $0.endName == "")
        }, sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        fd.fetchLimit = 15
        let drives = (try? ctx.fetch(fd)) ?? []
        for d in drives { await nameEnds(d) }
    }

    static func placeName(_ lat: Double, _ lon: Double) async -> String? {
        let geocoder = CLGeocoder()
        guard let p = try? await geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon)).first else {
            return nil
        }
        if let n = p.name, !n.isEmpty { return n }
        return p.thoroughfare ?? p.locality
    }
}
