import Foundation

// Drive detection state machine. Pure logic: no Core Location, no clock, no I/O,
// so every rule here is covered by unit tests that run in CI.
//
// The overall shape (wait at a geofence around the last stop, wake on exit, track
// with GPS, end the trip after a stretch without movement, then re-arm the geofence
// at the new stop) is adapted from e-mission's TripDiaryStateMachine
// (https://github.com/e-mission/e-mission-data-collection, BSD-3-Clause; notice in
// LICENSES/e-mission-data-collection-BSD-3-Clause.txt). Their accuracy-threshold
// and duplicate-point filters are carried over too. Glovebox adds the probing
// phase with Core Motion "automotive" confirmation, the parking-spot backfill and
// end-time back-dating.

enum MotionKind: String, Codable {
    case stationary, walking, running, cycling, automotive, unknown
}

struct MotionSample: Codable, Equatable {
    var kind: MotionKind
    /// Core Motion confidence medium or high.
    var confident: Bool
    var time: Date
}

enum TripPhase: String, Codable {
    /// Parked. GPS off; significant-change monitoring and the parking geofence are armed.
    case idle
    /// Woken up. A short GPS session decides whether this is a drive.
    case probing
    /// A drive is being recorded.
    case driving
}

struct TripConfig {
    /// Give up on a wake-up that never turns into a drive.
    var probeTimeout: TimeInterval = 300
    /// Give up sooner when Core Motion says walking and nothing is fast.
    var probeWalkGiveUp: TimeInterval = 120
    /// Two fixes at this speed (m/s, about 18 mph) confirm a drive on their own.
    var confirmSpeed: Double = 8
    /// With Core Motion "automotive", this speed or distance from the first fix confirms.
    var automotiveConfirmSpeed: Double = 3
    var automotiveConfirmDistance: Double = 150
    /// How recent an "automotive" reading must be to count.
    var automotiveWindow: TimeInterval = 120
    /// Fixes worse than this (m) are not used for the route or the distance.
    var maxRouteAccuracy: Double = 50
    /// Fixes worse than this (m) are ignored completely (e-mission uses 200).
    var maxAccuracy: Double = 100
    /// Below this speed (m/s, about 4.5 mph) the car counts as stopped.
    var slowSpeed: Double = 2
    /// Stopped this long ends the drive...
    var stopDuration: TimeInterval = 180
    /// ...or this long while Core Motion still says "in a car" (traffic, drive-thru).
    var stopDurationInCar: TimeInterval = 480
    /// Walking this long after stopping ends the drive right away.
    var walkEndDuration: TimeInterval = 40
    /// No usable GPS for this long ends the drive at the last fix (parking garage).
    var signalLossEnd: TimeInterval = 600
    /// Shorter drives are dropped (about 0.15 mi).
    var minDriveMeters: Double = 240
    /// A drive must reach this speed at least once (m/s, about 11 mph).
    var minDriveTopSpeed: Double = 5
    /// Backfill from the parking spot only when the first fix is this close.
    var maxBackfill: Double = 3000
    /// Roads are longer than the straight line; applied to the backfilled stretch only.
    var backfillDetour: Double = 1.2
    /// Jumps implying more than this (m/s) are GPS spikes.
    var maxPlausibleSpeed: Double = 70
    /// Fixes closer than this (m) to the previous route point add nothing (jitter).
    var minStepMeters: Double = 5
    /// Fixes arriving this soon after going idle are stragglers from the GPS just turned off.
    var idleSettle: TimeInterval = 60
}

struct FinishedTrip: Equatable {
    var start: Date
    var end: Date
    var meters: Double
    /// Route points, starting with the backfilled parking spot when there was one.
    var points: [GeoPoint]
    var backfilled: Bool
    var endReason: String
}

enum TripAction: Equatable {
    case startGPS
    case stopGPS
    case armGeofence(GeoPoint)
    case finish(FinishedTrip)
    case log(String)
}

enum TripEvent {
    case wake(Date, String)
    case location(GeoPoint)
    case motion(MotionSample)
    case tick(Date)
    case manualStart(Date)
    case manualEnd(Date)
}

/// Everything the machine remembers; saved to disk so a relaunch can resume a drive.
struct TripState: Codable, Equatable {
    var phase: TripPhase = .idle
    var parking: GeoPoint?
    var idleSince: Date?
    var probeStart: Date?
    var probeReason: String = ""
    var probeFixes: [GeoPoint] = []
    var lastAutomotive: Date?
    var lastMotion: MotionSample?
    var walkingSince: Date?
    var tripStart: Date?
    var points: [GeoPoint] = []
    var backfilled = false
    var backfillExtra: Double = 0
    var topSpeed: Double = 0
    var slowSince: GeoPoint?
    var lastFix: GeoPoint?
    var manual = false

    var currentMeters: Double { Geo.pathLength(points) + backfillExtra }
}

struct TripMachine {
    var state = TripState()
    var config = TripConfig()

    init(state: TripState = TripState(), config: TripConfig = TripConfig()) {
        self.state = state
        self.config = config
    }

    @discardableResult
    mutating func handle(_ event: TripEvent) -> [TripAction] {
        var out: [TripAction] = []
        switch event {
        case .wake(let t, let why):
            if state.phase == .idle {
                beginProbe(t, why, &out)
            } else {
                out.append(.log("Wake (\(why)) while \(state.phase.rawValue)"))
                out.append(.startGPS)
            }
        case .location(let p):
            onLocation(p, &out)
        case .motion(let m):
            onMotion(m, &out)
        case .tick(let t):
            onTick(t, &out)
        case .manualStart(let t):
            if state.phase == .driving {
                out.append(.log("Start drive ignored: already driving"))
            } else {
                if state.phase == .idle { out.append(.startGPS) }
                state.manual = true
                beginDrive(t, "started by hand", &out)
            }
        case .manualEnd(let t):
            switch state.phase {
            case .driving: endDrive(at: t, now: t, reason: "ended by hand", force: true, &out)
            case .probing: goIdle(t, "probe cancelled by hand", &out)
            case .idle: out.append(.log("End drive ignored: not driving"))
            }
        }
        return out
    }

    // MARK: Probing

    private mutating func beginProbe(_ t: Date, _ why: String, _ out: inout [TripAction]) {
        state.phase = .probing
        state.probeStart = t
        state.probeReason = why
        state.probeFixes = []
        state.walkingSince = nil
        out.append(.log("Woken (\(why)); checking for a drive"))
        out.append(.startGPS)
    }

    private mutating func evaluateProbe(_ now: Date, _ out: inout [TripAction]) {
        guard state.phase == .probing, let last = state.probeFixes.last else { return }
        let fast = state.probeFixes.suffix(6).filter {
            $0.speed >= config.confirmSpeed && $0.accuracy <= config.maxRouteAccuracy
        }.count >= 2
        if fast {
            beginDrive(now, "speed \(Int(last.speed * 2.237)) mph", &out)
            return
        }
        if let a = state.lastAutomotive, now.timeIntervalSince(a) <= config.automotiveWindow {
            let first = state.probeFixes.first ?? last
            let moved = Geo.distance(first, last)
            if last.speed >= config.automotiveConfirmSpeed || moved >= config.automotiveConfirmDistance {
                beginDrive(now, "Core Motion automotive, moved \(Int(moved)) m", &out)
            }
        }
    }

    // MARK: Driving

    private mutating func beginDrive(_ t: Date, _ why: String, _ out: inout [TripAction]) {
        state.phase = .driving
        state.points = []
        state.backfilled = false
        state.backfillExtra = 0
        state.topSpeed = 0
        state.slowSince = nil
        state.walkingSince = nil
        let good = state.probeFixes.filter { $0.accuracy <= config.maxRouteAccuracy }
        var start = good.first?.time ?? t

        if let park = state.parking, let first = good.first ?? state.lastFix {
            let d = Geo.distance(park, first)
            if d >= 30 && d <= config.maxBackfill {
                let guess = min(20, max(4, first.speed > 0 ? first.speed : 10))
                let est = first.time.addingTimeInterval(-d * config.backfillDetour / guess)
                var bp = park
                bp.time = max(park.time, min(est, first.time))
                bp.speed = -1
                state.points = [bp]
                state.backfilled = true
                state.backfillExtra = d * (config.backfillDetour - 1)
                start = bp.time
                out.append(.log("Backfilled \(Int(d)) m from the parking spot"))
            } else if d > config.maxBackfill {
                out.append(.log("No backfill: first fix \(Int(d)) m from parking spot"))
            }
        }
        state.tripStart = start
        for p in good { addRoutePoint(p) }
        state.probeFixes = []
        out.append(.log("Drive started (\(why))"))
    }

    private mutating func addRoutePoint(_ p: GeoPoint) {
        guard p.accuracy >= 0, p.accuracy <= config.maxRouteAccuracy else { return }
        if p.speed > state.topSpeed { state.topSpeed = p.speed }
        if let last = state.points.last {
            let dt = p.time.timeIntervalSince(last.time)
            guard dt > 0 else { return }
            let d = Geo.distance(last, p)
            let isBackfillLeg = state.backfilled && state.points.count == 1
            if !isBackfillLeg && d / dt > config.maxPlausibleSpeed { return }
            if d < config.minStepMeters { return }
            if state.points.count >= 2 && p.speed < 0 {
                // No speed from GPS: estimate from the step so top speed still means something.
                state.topSpeed = max(state.topSpeed, d / dt)
            }
        }
        state.points.append(p)
    }

    private func effectiveSpeed(_ p: GeoPoint) -> Double {
        if p.speed >= 0 { return p.speed }
        guard let prev = state.lastFix else { return 0 }
        let dt = p.time.timeIntervalSince(prev.time)
        return dt > 0 ? Geo.distance(prev, p) / dt : 0
    }

    private mutating func checkEnd(_ now: Date, _ out: inout [TripAction]) {
        guard state.phase == .driving, let slow = state.slowSince else { return }
        if let w = state.walkingSince, now.timeIntervalSince(w) >= config.walkEndDuration {
            endDrive(at: slow.time, now: now, reason: "walking", force: false, &out)
            return
        }
        let inCar = state.lastMotion?.kind == .automotive
            && (state.lastAutomotive.map { now.timeIntervalSince($0) <= 90 } ?? false)
        let limit = inCar ? config.stopDurationInCar : config.stopDuration
        if now.timeIntervalSince(slow.time) >= limit {
            endDrive(at: slow.time, now: now, reason: "stopped \(Int(limit / 60)) min", force: false, &out)
        }
    }

    private mutating func endDrive(at end: Date, now: Date, reason: String, force: Bool, _ out: inout [TripAction]) {
        let kept = state.points.filter { $0.time <= end }
        let route = kept.isEmpty ? state.points : kept
        let meters = Geo.pathLength(route) + state.backfillExtra
        let start = state.tripStart ?? route.first?.time ?? end
        let longEnough = meters >= config.minDriveMeters
        let fastEnough = state.topSpeed >= config.minDriveTopSpeed || state.manual
        if longEnough && fastEnough {
            let trip = FinishedTrip(start: start, end: max(end, start), meters: meters,
                                    points: route, backfilled: state.backfilled, endReason: reason)
            out.append(.finish(trip))
            out.append(.log(String(format: "Drive ended (%@): %.2f mi", reason, Geo.miles(fromMeters: meters))))
            if let stop = route.last { state.parking = stop }
        } else {
            out.append(.log(String(format: "Dropped (%@): %.0f m, top %.0f mph", reason, meters, state.topSpeed * 2.237)))
        }
        goIdle(max(now, end), nil, &out)
    }

    // MARK: Idle

    private mutating func goIdle(_ t: Date, _ why: String?, _ out: inout [TripAction]) {
        var fence = state.parking
        if state.phase == .probing, let here = state.probeFixes.last(where: { $0.accuracy <= config.maxRouteAccuracy }) {
            // Waiting somewhere new (walked away from the car): watch this spot instead.
            fence = here
        }
        state.phase = .idle
        state.idleSince = t
        state.probeStart = nil
        state.probeFixes = []
        state.points = []
        state.tripStart = nil
        state.slowSince = nil
        state.walkingSince = nil
        state.topSpeed = 0
        state.backfilled = false
        state.backfillExtra = 0
        state.manual = false
        if let why { out.append(.log(why)) }
        out.append(.stopGPS)
        if let fence { out.append(.armGeofence(fence)) }
    }

    // MARK: Inputs

    private mutating func onLocation(_ p: GeoPoint, _ out: inout [TripAction]) {
        guard p.accuracy >= 0, p.accuracy <= config.maxAccuracy else { return }
        if let prev = state.lastFix, prev.lat == p.lat, prev.lon == p.lon, prev.time == p.time { return }

        if state.phase == .idle {
            if let since = state.idleSince, p.time.timeIntervalSince(since) < config.idleSettle { return }
            beginProbe(p.time, "location update", &out)
        }

        let speed = effectiveSpeed(p)
        switch state.phase {
        case .idle:
            break
        case .probing:
            state.lastFix = p
            state.probeFixes.append(p)
            if state.probeFixes.count > 60 { state.probeFixes.removeFirst(state.probeFixes.count - 60) }
            evaluateProbe(p.time, &out)
        case .driving:
            state.lastFix = p
            addRoutePoint(p)
            if speed < config.slowSpeed {
                if state.slowSince == nil { state.slowSince = p }
            } else if speed > config.slowSpeed * 1.5 {
                state.slowSince = nil
                state.walkingSince = nil
            }
            checkEnd(p.time, &out)
        }
    }

    private mutating func onMotion(_ m: MotionSample, _ out: inout [TripAction]) {
        state.lastMotion = m
        if m.kind == .automotive && m.confident { state.lastAutomotive = m.time }
        if (m.kind == .walking || m.kind == .running) && m.confident {
            if state.walkingSince == nil { state.walkingSince = m.time }
        } else if m.kind != .unknown {
            state.walkingSince = nil
        }
        switch state.phase {
        case .idle: break
        case .probing: evaluateProbe(m.time, &out)
        case .driving: checkEnd(m.time, &out)
        }
    }

    private mutating func onTick(_ t: Date, _ out: inout [TripAction]) {
        switch state.phase {
        case .idle:
            break
        case .probing:
            guard let start = state.probeStart else { return }
            if t.timeIntervalSince(start) >= config.probeTimeout {
                goIdle(t, "No drive after \(Int(config.probeTimeout / 60)) min; back to waiting", &out)
            } else if let w = state.walkingSince, t.timeIntervalSince(w) >= config.probeWalkGiveUp {
                goIdle(t, "Walking, not driving; back to waiting", &out)
            }
        case .driving:
            checkEnd(t, &out)
            guard state.phase == .driving else { return }
            let lastSeen = state.lastFix?.time ?? state.tripStart ?? t
            if t.timeIntervalSince(lastSeen) >= config.signalLossEnd {
                let end = state.points.last?.time ?? lastSeen
                endDrive(at: end, now: t, reason: "no GPS for \(Int(config.signalLossEnd / 60)) min", force: false, &out)
            }
        }
    }
}
