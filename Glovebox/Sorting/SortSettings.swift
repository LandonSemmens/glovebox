import Foundation

/// The switches behind auto-sorting, kept in UserDefaults so views (`@AppStorage`) and the
/// code that sorts drives in the background read the same values.
enum SortSettings {
    static let suggestKey = "sort.suggest"
    static let autoKey = "sort.auto"
    static let routesKey = "sort.routes"
    static let calendarKey = "sort.calendar"
    static let workOnKey = "sort.work.on"
    static let workDaysKey = "sort.work.days"
    static let workStartKey = "sort.work.start"
    static let workEndKey = "sort.work.end"
    static let workPersonalKey = "sort.work.personal"

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }
    private static func int(_ key: String, _ fallback: Int) -> Int {
        UserDefaults.standard.object(forKey: key) as? Int ?? fallback
    }

    /// Master switch: suggestions at all.
    static var suggestionsOn: Bool { bool(suggestKey, true) }
    /// Let rules at or above the high-confidence line sort a drive without a tap.
    static var autoSortOn: Bool { bool(autoKey, false) }
    static var routesOn: Bool { bool(routesKey, true) }
    static var calendarOn: Bool { bool(calendarKey, false) }

    static var schedule: WorkSchedule {
        WorkSchedule(enabled: bool(workOnKey, false),
                     daysMask: int(workDaysKey, WorkSchedule.mondayToFriday),
                     startMinute: int(workStartKey, 9 * 60),
                     endMinute: int(workEndKey, 17 * 60),
                     personalOutside: bool(workPersonalKey, false))
    }
}
