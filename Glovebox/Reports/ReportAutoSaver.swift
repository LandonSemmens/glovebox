import Foundation
import SwiftData
import BackgroundTasks

/// Saves last month's report into the chosen folder once the month is over.
///
/// A free Apple ID has no push and no iCloud, so this has two triggers: a background app
/// refresh that iOS may run early on the 1st (iOS decides; it is not guaranteed), and a check
/// every time the app comes to the front, which always catches up. The newest saved month is
/// remembered, so a report is never written twice.
@MainActor
enum ReportAutoSaver {
    nonisolated static let taskID = "com.glovebox.app.reports"
    static let enabledKey = "reportAutoSave"
    static let scopeKey = "reportScope"
    private static let lastSavedKey = "reportLastSavedMonth"
    private static let statusKey = "reportAutoSaveStatus"

    static var lastSaved: MonthKey? {
        let v = UserDefaults.standard.object(forKey: lastSavedKey) as? Int
        return v.map { MonthKey(index: $0) }
    }

    static var status: String { UserDefaults.standard.string(forKey: statusKey) ?? "" }

    static var scope: ReportScope {
        ReportScope(rawValue: UserDefaults.standard.string(forKey: scopeKey) ?? "") ?? .business
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// Writes every due month. Returns true when nothing failed (including "nothing due").
    @discardableResult
    static func runIfDue(_ ctx: ModelContext, now: Date = .now) -> Bool {
        guard isEnabled, ReportFolder.isChosen else { return true }
        var ok = true
        for month in ReportSchedule.dueMonths(now: now, lastSaved: lastSaved) {
            do {
                try save(month, ctx)
                UserDefaults.standard.set(month.index, forKey: lastSavedKey)
                setStatus("Saved \(month.name) on \(ReportFormat.longDate(now))")
            } catch {
                setStatus("Could not save \(month.name): \(error.localizedDescription) Will try again.")
                ok = false
                break
            }
        }
        return ok
    }

    /// Saves one month now, whether or not it is due ("Save last month now" button).
    static func save(_ month: MonthKey, _ ctx: ModelContext) throws {
        let report = ReportData.build(.month(month), scope: scope, ctx)
        let base = ReportNaming.baseName(for: report.range, scope: report.scope)
        try ReportFolder.write([
            (name: base + ".pdf", data: ReportPDF.render(report)),
            (name: base + ".csv", data: ReportCSV.data(report)),
        ])
        DebugLog.shared.add("Report saved: \(base) (\(report.totals.drives) drives)")
    }

    private static func setStatus(_ s: String) {
        UserDefaults.standard.set(s, forKey: statusKey)
        DebugLog.shared.add("Auto-save: \(s)")
    }

    // MARK: Background refresh

    /// Call once while the app launches (before it finishes launching).
    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            Task { @MainActor in handle(task) }
        }
    }

    private static func handle(_ task: BGTask) {
        scheduleNext()
        var finished = false
        let finish: (Bool) -> Void = { success in
            guard !finished else { return }
            finished = true
            task.setTaskCompleted(success: success)
        }
        task.expirationHandler = { Task { @MainActor in finish(false) } }
        finish(runIfDue(Database.container.mainContext))
    }

    /// Asks iOS for a refresh early on the 1st of next month. Called when the app goes to the background.
    static func scheduleNext(now: Date = .now) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
        guard isEnabled, ReportFolder.isChosen else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = ReportSchedule.nextRunDate(after: now)
        try? BGTaskScheduler.shared.submit(request)
    }
}
