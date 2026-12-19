import Foundation
import Combine
import CoreLocation
import CoreMotion
import SwiftData
import UIKit
import UserNotifications

/// Connects Core Location and Core Motion to the pure TripMachine and saves finished drives.
///
/// Wake-ups: significant-location-change monitoring (always on) and a geofence around the
/// last parking spot. After a geofence is armed its state is checked right away, because iOS
/// only reports an inside-to-outside crossing: if we are already outside, that is a wake-up
/// too (lesson from e-mission's TripDiaryDelegate, BSD-3-Clause; see LICENSES/).
@MainActor
final class DriveTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = DriveTracker()

    @Published private(set) var phase: TripPhase = .idle
    @Published private(set) var liveMiles: Double = 0
    /// GPS points of the drive being recorded (empty when not driving), for the live map.
    @Published private(set) var liveRoute: [GeoPoint] = []
    @Published private(set) var health: [HealthIssue] = []
    @Published private(set) var lastFixAccuracy: Double?
    @Published private(set) var lastDriveSaved: Date?

    private enum Key {
        static let forceQuit = "tracking.forceQuitAt"
        static let downgraded = "tracking.downgradedAt"
        static let lastPermission = "tracking.lastPermission"
        static let askedAlways = "tracking.askedAlways"
        static let markedBusiness = "drive.markedBusiness"
    }

    private let manager = CLLocationManager()
    private let motion = CMMotionActivityManager()
    private var machine: TripMachine
    private let stateURL: URL
    private let log = DebugLog.shared
    private let regionID = "glovebox.parking"
    private let fenceRadius: CLLocationDistance = 150
    private var gpsOn = false
    private var started = false
    private var wantsAlways = false
    private var tickTimer: Timer?
    private var backgroundSession: CLBackgroundActivitySession?
    private var lastPersist = Date.distantPast
    private var lastProgressLog = Date.distantPast
    /// Set by Mark business (Live Activity button or Shortcuts) while a drive is recorded.
    @Published private(set) var markedBusiness = UserDefaults.standard.bool(forKey: Key.markedBusiness) {
        didSet { UserDefaults.standard.set(markedBusiness, forKey: Key.markedBusiness) }
    }

    private override init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        stateURL = dir.appendingPathComponent("tracker-state.plist")
        machine = TripMachine(state: DriveTracker.loadState(stateURL) ?? TripState())
        super.init()
        manager.delegate = self
        DriveBridge.handler = { [weak self] command in self?.handle(command) }
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        phase = machine.state.phase
    }

    // MARK: Lifecycle

    func start(launchOptions: [UIApplication.LaunchOptionsKey: Any]?) {
        guard !started else { return }
        started = true
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = false
        let byLocation = launchOptions?[.location] != nil
        log.add("Launch\(byLocation ? " by iOS for a location event" : ""); state \(machine.state.phase.rawValue)")
        refreshHealth()
        armBackground()
        switch machine.state.phase {
        case .idle:
            if byLocation { feed(.wake(Date(), "relaunched by iOS")) }
        case .probing, .driving:
            log.add("Resuming \(machine.state.phase.rawValue) after relaunch")
            setGPS(true)
        }
    }

    func appWillTerminate() {
        persist()
        guard manager.authorizationStatus == .authorizedAlways else { return }
        UserDefaults.standard.set(Date(), forKey: Key.forceQuit)
        log.add("App closed from the app switcher")
        Notify.post(id: "forcequit", title: "Glovebox stopped tracking",
                    body: "It was closed from the app switcher. Open it again so drives keep logging.")
    }

    func appDidEnterBackground() { persist() }

    func appBecameActive() {
        refreshHealth()
        armBackground()
        // The app is open, so iOS allows a Live Activity now: this is how a drive detected in the
        // background gets one once Landon taps the "drive detected" notification.
        if phase == .driving {
            LiveDriveActivity.shared.begin(startedAt: machine.state.tripStart ?? Date(), miles: liveMiles,
                                           business: markedBusiness)
        } else {
            LiveDriveActivity.shared.endAll()
        }
        // Not before onboarding has explained notifications.
        if Notify.enabled && Onboarding.isDone { Notify.requestPermission() }
    }

    // MARK: Manual control (debug screen, App Intents, Live Activity buttons)

    func startDriveNow() { feed(.manualStart(Date())) }
    func endDriveNow() { feed(.manualEnd(Date())) }

    /// Marks the drive being recorded as business; it is saved already sorted.
    func markBusinessNow() {
        guard phase == .driving else {
            log.add("Mark business ignored: not driving")
            return
        }
        markedBusiness = true
        log.add("Marked as business")
        LiveDriveActivity.shared.update(miles: liveMiles, business: true, force: true)
    }

    var driveStartedAt: Date? { phase == .driving ? machine.state.tripStart : nil }

    private func handle(_ command: DriveCommand) {
        log.add("Command from Shortcuts or the live card: \(command)")
        switch command {
        case .start: startDriveNow()
        case .end: endDriveNow()
        case .markBusiness: markBusinessNow()
        }
    }

    var stateSummary: String {
        let s = machine.state
        var parts = ["phase \(s.phase.rawValue)"]
        if let p = s.parking { parts.append(String(format: "parking %.5f,%.5f", p.lat, p.lon)) }
        if s.phase == .driving { parts.append("\(s.points.count) pts, \(Fmt.miles(liveMiles)) mi") }
        return parts.joined(separator: " · ")
    }

    // MARK: Machine

    private func feed(_ event: TripEvent) {
        let before = machine.state.phase
        let milesBefore = liveMiles
        let actions = machine.handle(event)
        for a in actions { run(a) }
        phase = machine.state.phase
        liveMiles = phase == .driving ? Geo.miles(fromMeters: machine.state.currentMeters) : 0
        // The live map draws the route as it grows; publish only when a point was added or dropped.
        let points = phase == .driving ? machine.state.points : []
        if points.count != liveRoute.count || points.last != liveRoute.last { liveRoute = points }
        if phase == .driving && Date().timeIntervalSince(lastProgressLog) > 120 {
            lastProgressLog = Date()
            log.add(String(format: "Driving: %.2f mi, %d pts, last fix ±%.0f m", liveMiles,
                           machine.state.points.count, lastFixAccuracy ?? -1))
        }
        syncLiveActivity(before: before, milesBefore: milesBefore)
        if phase != before || Date().timeIntervalSince(lastPersist) > 30 { persist() }
    }

    /// Keeps the Live Activity and the local notifications in step with the drive.
    private func syncLiveActivity(before: TripPhase, milesBefore: Double) {
        let live = LiveDriveActivity.shared
        if phase == .driving {
            if before != .driving {
                markedBusiness = false
                live.begin(startedAt: machine.state.tripStart ?? Date(), miles: liveMiles, business: false)
                // Detected on its own in the background: no Live Activity is possible without push.
                if !machine.state.manual && Notify.enabled && UIApplication.shared.applicationState != .active {
                    let n = DriveNotices.detected()
                    Notify.post(id: "detected", title: n.title, body: n.body)
                }
            } else {
                live.update(miles: liveMiles, business: markedBusiness)
            }
        } else if before == .driving {
            live.end(miles: milesBefore, business: markedBusiness)
            markedBusiness = false
        }
    }

    private func run(_ action: TripAction) {
        switch action {
        case .startGPS: setGPS(true)
        case .stopGPS: setGPS(false)
        case .armGeofence(let p): armGeofence(p)
        case .log(let s): log.add(s)
        case .finish(let trip):
            let d = DriveSaver.save(trip, in: Database.container.mainContext)
            lastDriveSaved = Date()
            if markedBusiness { Store.sort(d, as: .business, in: Database.container.mainContext) }
            if Notify.enabled {
                let n = DriveNotices.logged(miles: d.miles, value: d.miles * MileageRates.rate(on: d.startDate),
                                            business: d.classification == .business)
                let unsorted = d.classification == .unsorted
                Notify.post(id: "logged.\(Int(d.startDate.timeIntervalSince1970))", title: n.title, body: n.body,
                            category: unsorted ? NotificationRouter.loggedCategory : "",
                            info: [NotificationRouter.driveKey: d.startDate.timeIntervalSince1970])
            }
            log.add(String(format: "Saved drive %.2f mi, %@ to %@%@", d.miles,
                           trip.start.formatted(date: .omitted, time: .shortened),
                           trip.end.formatted(date: .omitted, time: .shortened),
                           trip.backfilled ? ", start backfilled" : ""))
        }
    }

    private func persist() {
        lastPersist = Date()
        if let data = try? PropertyListEncoder().encode(machine.state) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    private static func loadState(_ url: URL) -> TripState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(TripState.self, from: data)
    }

    // MARK: Sensors

    private func armBackground() {
        guard manager.authorizationStatus == .authorizedAlways else { return }
        manager.startMonitoringSignificantLocationChanges()
        if machine.state.phase == .idle, let p = machine.state.parking,
           !manager.monitoredRegions.contains(where: { $0.identifier == regionID }) {
            armGeofence(p)
        }
    }

    private func setGPS(_ on: Bool) {
        if on {
            guard !gpsOn else { return }
            gpsOn = true
            manager.startUpdatingLocation()
            backgroundSession = CLBackgroundActivitySession()
            startMotion()
            tickTimer?.invalidate()
            tickTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.feed(.tick(Date())) }
            }
            log.add("GPS on")
        } else {
            guard gpsOn else { return }
            gpsOn = false
            manager.stopUpdatingLocation()
            backgroundSession?.invalidate()
            backgroundSession = nil
            motion.stopActivityUpdates()
            tickTimer?.invalidate()
            tickTimer = nil
            log.add("GPS off")
        }
    }

    private func armGeofence(_ p: GeoPoint) {
        for r in manager.monitoredRegions where r.identifier == regionID { manager.stopMonitoring(for: r) }
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
            log.add("Geofencing not available on this device")
            return
        }
        let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon),
                                      radius: fenceRadius, identifier: regionID)
        region.notifyOnExit = true
        region.notifyOnEntry = false
        manager.startMonitoring(for: region)
        log.add(String(format: "Geofence armed at %.5f,%.5f (%.0f m)", p.lat, p.lon, fenceRadius))
    }

    private func startMotion() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        let now = Date()
        // Recent history: if the phone already knew it was in a car, use that right away.
        motion.queryActivityStarting(from: now.addingTimeInterval(-180), to: now, to: .main) { [weak self] acts, _ in
            MainActor.assumeIsolated {
                guard let self, let acts else { return }
                for (i, a) in acts.enumerated() where a.automotive && a.confidence != .low {
                    let until = i + 1 < acts.count ? acts[i + 1].startDate : Date()
                    self.feed(.motion(MotionSample(kind: .automotive, confident: true, time: until)))
                }
            }
        }
        motion.startActivityUpdates(to: .main) { [weak self] a in
            MainActor.assumeIsolated {
                guard let self, let a else { return }
                self.feed(.motion(DriveTracker.sample(a)))
            }
        }
    }

    private static func sample(_ a: CMMotionActivity) -> MotionSample {
        let kind: MotionKind
        if a.automotive { kind = .automotive }
        else if a.cycling { kind = .cycling }
        else if a.running { kind = .running }
        else if a.walking { kind = .walking }
        else if a.stationary { kind = .stationary }
        else { kind = .unknown }
        return MotionSample(kind: kind, confident: a.confidence != .low, time: Date())
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { self.received(locations) }
    }

    private func received(_ locations: [CLLocation]) {
        for loc in locations {
            if machine.state.phase == .idle {
                let sinceIdle = Date().timeIntervalSince(machine.state.idleSince ?? .distantPast)
                if sinceIdle < 60 { continue } // stragglers right after the GPS was turned off
                feed(.wake(Date(), String(format: "significant change, ±%.0f m", loc.horizontalAccuracy)))
            }
            lastFixAccuracy = loc.horizontalAccuracy
            let speed = loc.speedAccuracy >= 0 ? loc.speed : -1
            feed(.location(GeoPoint(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                                    time: loc.timestamp, accuracy: loc.horizontalAccuracy, speed: speed)))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let id = region.identifier
        MainActor.assumeIsolated {
            guard id == self.regionID else { return }
            self.feed(.wake(Date(), "left the parking spot"))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        // Asking for the state immediately after starting can fail; e-mission waits half a second.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            manager.requestState(for: region)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        let id = region.identifier
        MainActor.assumeIsolated {
            guard id == self.regionID, state == .outside, self.machine.state.phase == .idle else { return }
            self.feed(.wake(Date(), "already outside the parking geofence"))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        let msg = error.localizedDescription
        MainActor.assumeIsolated { self.log.add("Geofence failed: \(msg)") }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as? CLError)?.code
        let msg = error.localizedDescription
        MainActor.assumeIsolated {
            if code == .locationUnknown { return } // transient, iOS keeps trying
            self.log.add("Location error: \(msg)")
            self.refreshHealth()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { self.authorizationChanged() }
    }

    private func authorizationChanged() {
        let now = permission
        let previous = UserDefaults.standard.string(forKey: Key.lastPermission)
        if previous != now.rawValue {
            log.add("Location permission: \(previous ?? "none") -> \(now.rawValue), precise \(manager.accuracyAuthorization == .fullAccuracy)")
            UserDefaults.standard.set(now.rawValue, forKey: Key.lastPermission)
            if previous == LocationPermission.always.rawValue && now != .always {
                UserDefaults.standard.set(Date(), forKey: Key.downgraded)
                Notify.post(id: "permission", title: "Glovebox tracking is off",
                            body: "Location is no longer set to Always. Open Glovebox to fix it.")
            }
        }
        if now == .always { UserDefaults.standard.removeObject(forKey: Key.downgraded) }
        if wantsAlways && now == .whenInUse {
            wantsAlways = false
            UserDefaults.standard.set(true, forKey: Key.askedAlways)
            manager.requestAlwaysAuthorization()
        } else if now == .always || now == .whenInUse {
            // Onboarding explains Motion first; until it is done the prompt waits for its own button.
            if Onboarding.isDone && CMMotionActivityManager.authorizationStatus() == .notDetermined { askMotion() }
        }
        armBackground()
        refreshHealth()
    }

    // MARK: Health

    private var permission: LocationPermission {
        switch manager.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        case .denied: return .denied
        case .authorizedAlways: return .always
        case .authorizedWhenInUse: return .whenInUse
        @unknown default: return .denied
        }
    }

    func refreshHealth() {
        var i = HealthInput()
        i.servicesOn = CLLocationManager.locationServicesEnabled()
        i.permission = permission
        i.precise = manager.accuracyAuthorization == .fullAccuracy
        if !CMMotionActivityManager.isActivityAvailable() {
            i.motion = .unavailable
        } else {
            switch CMMotionActivityManager.authorizationStatus() {
            case .notDetermined: i.motion = .notDetermined
            case .restricted: i.motion = .restricted
            case .denied: i.motion = .denied
            case .authorized: i.motion = .authorized
            @unknown default: i.motion = .authorized
            }
        }
        i.backgroundRefreshOn = UIApplication.shared.backgroundRefreshStatus == .available
        i.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        i.forceQuitAt = UserDefaults.standard.object(forKey: Key.forceQuit) as? Date
        i.downgradedAt = UserDefaults.standard.object(forKey: Key.downgraded) as? Date
        health = TrackingHealth.issues(i)
    }

    var trackingOn: Bool { !health.contains { $0.blocking } }

    func fix(_ issue: HealthIssue) {
        switch issue.fix {
        case .openSettings: openSettings()
        case .dismissForceQuit:
            UserDefaults.standard.removeObject(forKey: Key.forceQuit)
            refreshHealth()
        case .askPermission:
            if issue.id == "motion" { askMotion() } else { askLocation() }
        case .noFix: break
        }
    }

    func askLocation() {
        switch manager.authorizationStatus {
        case .notDetermined:
            wantsAlways = true
            manager.requestWhenInUseAuthorization()
            if Onboarding.isDone { Notify.requestPermission() }
        case .authorizedWhenInUse:
            if UserDefaults.standard.bool(forKey: Key.askedAlways) {
                openSettings()
            } else {
                UserDefaults.standard.set(true, forKey: Key.askedAlways)
                manager.requestAlwaysAuthorization()
            }
        default:
            openSettings()
        }
    }

    func askMotion() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        let now = Date()
        motion.queryActivityStarting(from: now.addingTimeInterval(-60), to: now, to: .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refreshHealth() }
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

enum Notify {
    static let enabledKey = "notify.drives.enabled"

    /// Settings switch for the "drive detected" and "drive logged" notifications. On by default.
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(id: String, title: String, body: String, category: String = "",
                     info: [String: Double] = [:]) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = category
        content.userInfo = info
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
