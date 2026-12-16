import Foundation

// SideStore refresh reminder (Phase 8). An app signed with a free Apple ID stops opening 7 days
// after it was signed. The app can't see SideStore, so it works the expiry out from what it can
// see, and the user can say "I refreshed it today" by hand. All the date math is here.

enum RefreshSource: String, Equatable {
    /// The expiry date inside the app's provisioning profile (the most exact).
    case profile
    /// "I refreshed it on ..." typed in by hand.
    case manual
    /// Seven days after this build was first seen running.
    case installDate
}

struct RefreshExpiry: Equatable {
    var date: Date
    var source: RefreshSource
}

enum RefreshKind: String, Equatable {
    case dayBefore, hoursBefore, expired
}

struct ReminderSlot: Equatable {
    var kind: RefreshKind
    var fire: Date
    var id: String { "refresh." + kind.rawValue }
}

enum RefreshReminder {
    static let lifetime: TimeInterval = 7 * 86_400
    /// A profile that is good for longer than this belongs to a paid developer account: no reminders needed.
    static let longProfile: TimeInterval = 8 * 86_400

    /// When the signature runs out, from the best evidence. The latest estimate wins, because every
    /// refresh moves the date forward, so an older note can never beat newer information.
    /// Returns nil for a long-lived (paid-account) profile, or when nothing is known.
    static func expiry(profileExpiry: Date?, manualRefreshedAt: Date?, installedAt: Date?, now: Date) -> RefreshExpiry? {
        var best: RefreshExpiry?
        func consider(_ c: RefreshExpiry) {
            if best == nil || c.date > best!.date { best = c }
        }
        if let p = profileExpiry {
            if p.timeIntervalSince(now) > longProfile { return nil }
            consider(RefreshExpiry(date: p, source: .profile))
        }
        if let m = manualRefreshedAt {
            consider(RefreshExpiry(date: min(m, now).addingTimeInterval(lifetime), source: .manual))
        }
        if let i = installedAt {
            consider(RefreshExpiry(date: min(i, now).addingTimeInterval(lifetime), source: .installDate))
        }
        return best
    }

    /// Phone-friendly times for the reminders: a day before, a few hours before, and just after
    /// it runs out. Nothing is sent between 22:00 and 08:00 (moved to 21:30 the evening before,
    /// or for the "ran out" note to 08:00); times already past are dropped.
    static func slots(expiry: Date, now: Date, calendar: Calendar = .current) -> [ReminderSlot] {
        var out: [ReminderSlot] = []
        let wanted: [(RefreshKind, Date, Bool)] = [
            (.dayBefore, expiry.addingTimeInterval(-24 * 3600), false),
            (.hoursBefore, expiry.addingTimeInterval(-3 * 3600), false),
            (.expired, expiry.addingTimeInterval(3600), true),
        ]
        for (kind, raw, later) in wanted {
            let t = quietHoursAdjusted(raw, later: later, calendar: calendar)
            guard t > now.addingTimeInterval(60) else { continue }
            if let last = out.last, abs(t.timeIntervalSince(last.fire)) < 3600 { continue }
            out.append(ReminderSlot(kind: kind, fire: t))
        }
        return out
    }

    static func quietHoursAdjusted(_ date: Date, later: Bool, calendar: Calendar) -> Date {
        let hour = calendar.component(.hour, from: date)
        guard hour >= 22 || hour < 8 else { return date }
        let startOfDay = calendar.startOfDay(for: date)
        func at(_ day: Date, _ h: Int, _ m: Int) -> Date { calendar.date(bySettingHour: h, minute: m, second: 0, of: day) ?? day }
        if later {
            let day = hour >= 22 ? (calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay) : startOfDay
            return at(day, 8, 0)
        }
        let day = hour >= 22 ? startOfDay : (calendar.date(byAdding: .day, value: -1, to: startOfDay) ?? startOfDay)
        return at(day, 21, 30)
    }

    /// Whole days left, rounded down (0 when under a day, negative once it has run out).
    static func daysLeft(until expiry: Date, now: Date) -> Int {
        Int((expiry.timeIntervalSince(now) / 86_400).rounded(.down))
    }
}

/// Reads the expiry date out of an `embedded.mobileprovision` file. The file is a signed (CMS)
/// wrapper around an XML property list, so the plist is cut out of the bytes and read normally.
enum ProvisioningProfile {
    static func expirationDate(from file: Data) -> Date? {
        guard let start = file.range(of: Data("<?xml".utf8)),
              let end = file.range(of: Data("</plist>".utf8), in: start.lowerBound..<file.endIndex) else { return nil }
        let plist = file.subdata(in: start.lowerBound..<end.upperBound)
        guard let obj = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil),
              let dict = obj as? [String: Any] else { return nil }
        return dict["ExpirationDate"] as? Date
    }
}
