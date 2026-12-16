import SwiftData

/// One model container for the UI and for the background tracker.
enum Database {
    @MainActor static let container: ModelContainer = {
        let schema = Schema([Drive.self, Vehicle.self, Purpose.self, Place.self, Client.self, Route.self, Expense.self, OdometerReading.self])
        do { return try ModelContainer(for: schema) }
        catch { fatalError("Could not open the drive database: \(error)") }
    }()
}
