import Foundation

enum LocationPermission: String, Codable {
    case notDetermined, denied, restricted, whenInUse, always
}

enum MotionPermission: String, Codable {
    case notDetermined, denied, restricted, authorized, unavailable
}

/// What the phone reports about the things tracking depends on.
struct HealthInput: Equatable {
    var servicesOn = true
    var permission: LocationPermission = .always
    var precise = true
    var motion: MotionPermission = .authorized
    var backgroundRefreshOn = true
    var lowPowerMode = false
    /// Set when the app was swiped away from the app switcher while tracking.
    var forceQuitAt: Date?
    /// Set when location permission dropped below Always.
    var downgradedAt: Date?
}

struct HealthIssue: Equatable, Identifiable {
    enum Fix: Equatable { case askPermission, openSettings, dismissForceQuit, noFix }
    let id: String
    /// True when no drives will be caught at all until it's fixed.
    let blocking: Bool
    let title: String
    let detail: String
    let fix: Fix
}

enum TrackingHealth {
    static func issues(_ i: HealthInput) -> [HealthIssue] {
        var out: [HealthIssue] = []
        let changed = i.downgradedAt.map { " Permission changed \(stamp($0))." } ?? ""

        if !i.servicesOn {
            out.append(HealthIssue(id: "services", blocking: true, title: "Location Services are off",
                                   detail: "Turn them on in Settings > Privacy & Security > Location Services.",
                                   fix: .openSettings))
        } else {
            switch i.permission {
            case .notDetermined:
                out.append(HealthIssue(id: "permission", blocking: true, title: "Tracking isn't turned on",
                                       detail: "Allow location so Glovebox can log drives on its own.",
                                       fix: .askPermission))
            case .denied, .restricted:
                out.append(HealthIssue(id: "permission", blocking: true, title: "Location access is off",
                                       detail: "Set Settings > Glovebox > Location to Always." + changed,
                                       fix: .openSettings))
            case .whenInUse:
                out.append(HealthIssue(id: "permission", blocking: true, title: "Location is only While Using",
                                       detail: "Drives are missed while the app is closed. Choose Always." + changed,
                                       fix: .askPermission))
            case .always:
                break
            }
            if i.permission != .denied && i.permission != .restricted && !i.precise {
                out.append(HealthIssue(id: "precise", blocking: true, title: "Precise Location is off",
                                       detail: "Miles can't be measured without it. Turn on Precise Location in Settings > Glovebox > Location.",
                                       fix: .openSettings))
            }
        }

        switch i.motion {
        case .denied, .restricted:
            out.append(HealthIssue(id: "motion", blocking: false, title: "Motion & Fitness is off",
                                   detail: "Drives still log, but starts and ends are slower and less exact.",
                                   fix: .openSettings))
        case .notDetermined:
            out.append(HealthIssue(id: "motion", blocking: false, title: "Motion access not asked yet",
                                   detail: "Lets Glovebox tell driving from walking.",
                                   fix: .askPermission))
        case .authorized, .unavailable:
            break
        }

        if !i.backgroundRefreshOn {
            out.append(HealthIssue(id: "refresh", blocking: false, title: "Background App Refresh is off",
                                   detail: "iOS may not wake Glovebox for a drive. Turn it on in Settings > General > Background App Refresh.",
                                   fix: .openSettings))
        }
        if i.lowPowerMode {
            out.append(HealthIssue(id: "lowpower", blocking: false, title: "Low Power Mode is on",
                                   detail: "iOS may wake Glovebox late, so the start of a drive can be missed.",
                                   fix: .noFix))
        }
        if let q = i.forceQuitAt {
            out.append(HealthIssue(id: "forcequit", blocking: false, title: "Glovebox was closed",
                                   detail: "It was swiped away in the app switcher \(stamp(q)). iOS doesn't wake a closed app, so drives may be missing. Leave it open in the background.",
                                   fix: .dismissForceQuit))
        }
        return out
    }

    static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }
}
