import Foundation

/// Decides when the Live Activity needs a fresh number. iOS limits how often an
/// activity may update, so tiny changes and bursts are skipped. Pure logic, unit tested.
struct LiveUpdateThrottle {
    /// Update when the miles moved at least this much...
    var minMiles = 0.05
    /// ...or when this long passed and the miles changed at all.
    var quietInterval: TimeInterval = 20
    /// Never more often than this.
    var minInterval: TimeInterval = 4

    private var lastMiles: Double?
    private var lastTime: Date?

    init() {}

    mutating func reset() {
        lastMiles = nil
        lastTime = nil
    }

    /// `force` is for changes the user made (Mark business): always goes through.
    mutating func shouldUpdate(miles: Double, now: Date, force: Bool = false) -> Bool {
        guard let lm = lastMiles, let lt = lastTime else { return record(miles, now) }
        if force { return record(miles, now) }
        let dt = now.timeIntervalSince(lt)
        if dt < minInterval { return false }
        if miles - lm >= minMiles { return record(miles, now) }
        if dt >= quietInterval && miles != lm { return record(miles, now) }
        return false
    }

    private mutating func record(_ miles: Double, _ now: Date) -> Bool {
        lastMiles = miles
        lastTime = now
        return true
    }
}

/// Text of the local notifications.
enum DriveNotices {
    struct Text: Equatable {
        var title: String
        var body: String
    }

    static func money(_ v: Double) -> String { String(format: "$%.2f", v) }
    static func miles(_ m: Double) -> String { String(format: "%.1f", m) }

    /// `value` is miles times the rate that applies to the drive's date.
    static func logged(miles m: Double, value: Double, business: Bool) -> Text {
        let tail = business ? "Business, \(money(value))" : "\(money(value)) if business. Press and hold to sort it."
        return Text(title: "Drive logged", body: "\(miles(m)) mi. \(tail)")
    }

    static func detected() -> Text {
        Text(title: "Drive detected",
             body: "Glovebox is recording. Tap to open it and see the drive live.")
    }
}
