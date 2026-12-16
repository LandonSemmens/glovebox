import Foundation
import EventKit
import CoreLocation

/// Read-only look at the calendar for the hours around a drive. Needs the "full access"
/// calendar permission (iOS has no read-only level); nothing is ever written or sent anywhere.
@MainActor
final class CalendarSource {
    static let shared = CalendarSource()
    private let store = EKEventStore()
    /// Event address -> [lat, lon], or [] when the address could not be found. Geocoding is rate limited.
    private var geocoded: [String: [Double]] = [:]

    var isAuthorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var isDenied: Bool {
        let s = EKEventStore.authorizationStatus(for: .event)
        return s == .denied || s == .restricted
    }

    func requestAccess() async -> Bool {
        if isAuthorized { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    /// Timed events that overlap the span, with coordinates where the event has an address.
    func events(from start: Date, to end: Date) async -> [CalendarEvent] {
        guard isAuthorized else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        var out: [CalendarEvent] = []
        for e in store.events(matching: predicate) where !e.isAllDay && e.status != .canceled {
            var lat: Double?, lon: Double?
            if let g = e.structuredLocation?.geoLocation {
                lat = g.coordinate.latitude
                lon = g.coordinate.longitude
            } else if let address = e.location?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty,
                      let c = await coordinates(of: address) {
                lat = c.0
                lon = c.1
            }
            out.append(CalendarEvent(title: e.title ?? "", start: e.startDate, end: e.endDate, lat: lat, lon: lon))
        }
        return out
    }

    private func coordinates(of address: String) async -> (Double, Double)? {
        if let hit = geocoded[address] { return hit.count == 2 ? (hit[0], hit[1]) : nil }
        let places = try? await CLGeocoder().geocodeAddressString(address)
        if let c = places?.first?.location?.coordinate {
            geocoded[address] = [c.latitude, c.longitude]
            return (c.latitude, c.longitude)
        }
        // A failed lookup may be the network; only remember it when the geocoder answered with nothing.
        if places != nil { geocoded[address] = [] }
        return nil
    }
}
