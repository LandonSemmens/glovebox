import Foundation
import SwiftData

enum Classification: String, CaseIterable, Identifiable {
    case unsorted, business, personal
    var id: String { rawValue }
    var label: String {
        switch self {
        case .unsorted: return "Unsorted"
        case .business: return "Business"
        case .personal: return "Personal"
        }
    }
}

enum ExpenseKind: String, CaseIterable, Identifiable {
    case parking, toll, gas, other
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .parking: return "parkingsign.circle"
        case .toll: return "road.lanes"
        case .gas: return "fuelpump"
        case .other: return "dollarsign.circle"
        }
    }
    var category: ExpenseCategory { ExpenseCategory(rawValue: rawValue) ?? .other }
}

@Model
final class Vehicle {
    var name: String = ""
    var isDefault: Bool = false
    var startOdometer: Double = 0
    /// Odometer readings with an optional photo (Phase 7), e.g. one at the start of each year.
    @Relationship(deleteRule: .cascade, inverse: \OdometerReading.vehicle) var readings: [OdometerReading] = []
    init(name: String, isDefault: Bool = false, startOdometer: Double = 0) {
        self.name = name
        self.isDefault = isDefault
        self.startOdometer = startOdometer
    }
}

@Model
final class Purpose {
    var name: String = ""
    var classificationRaw: String = Classification.business.rawValue
    var sortOrder: Int = 0
    var isBuiltIn: Bool = false
    var classification: Classification {
        get { Classification(rawValue: classificationRaw) ?? .business }
        set { classificationRaw = newValue.rawValue }
    }
    init(name: String, classification: Classification, sortOrder: Int, isBuiltIn: Bool = false) {
        self.name = name
        self.classificationRaw = classification.rawValue
        self.sortOrder = sortOrder
        self.isBuiltIn = isBuiltIn
    }
}

@Model
final class Place {
    var name: String = ""
    var address: String = ""
    var latitude: Double = 0
    var longitude: Double = 0
    /// How far from the point still counts as being there, in meters.
    var radius: Double = 150
    /// Default for drives that end here (or start here): Business, Personal, or Unsorted for none.
    var classificationRaw: String = Classification.unsorted.rawValue
    var purposeName: String = ""
    var clientName: String = ""
    var classification: Classification {
        get { Classification(rawValue: classificationRaw) ?? .unsorted }
        set { classificationRaw = newValue.rawValue }
    }
    init(name: String, address: String = "", latitude: Double = 0, longitude: Double = 0, radius: Double = 150) {
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
    }
}

@Model
final class Client {
    var name: String = ""
    init(name: String) { self.name = name }
}

/// GPS points of a drive, stored as flat [lat, lon, lat, lon, ...] (filled by Phase 2).
/// `times` (seconds since 1970, one per point) is saved since Phase 7; older routes have none
/// and get times spread by distance when they are split (`Track.points`).
@Model
final class Route {
    var coordinates: [Double] = []
    var times: [Double] = []
    init(coordinates: [Double] = [], times: [Double] = []) {
        self.coordinates = coordinates
        self.times = times
    }
}

/// An odometer reading for a vehicle, with an optional photo kept as a file (see `PhotoStore`).
@Model
final class OdometerReading {
    var date: Date = Date()
    var reading: Double = 0
    var photoFile: String = ""
    var vehicle: Vehicle?
    init(date: Date, reading: Double, photoFile: String = "") {
        self.date = date
        self.reading = reading
        self.photoFile = photoFile
    }
}

@Model
final class Expense {
    var kindRaw: String = ExpenseKind.other.rawValue
    var amount: Double = 0
    var date: Date = Date()
    var note: String = ""
    /// Receipt photo file name in the app's Receipts folder ("" for none). Photos are files, not
    /// database blobs, so the store stays small.
    var receiptFile: String = ""
    var drive: Drive?
    var kind: ExpenseKind {
        get { ExpenseKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }
    init(kind: ExpenseKind, amount: Double, date: Date = Date(), note: String = "") {
        self.kindRaw = kind.rawValue
        self.amount = amount
        self.date = date
        self.note = note
    }
}

@Model
final class Drive {
    var startDate: Date = Date()
    var endDate: Date = Date()
    var startName: String = ""
    var endName: String = ""
    var miles: Double = 0
    var classificationRaw: String = Classification.unsorted.rawValue
    var notes: String = ""
    var parking: Double = 0
    var tolls: Double = 0
    var isManual: Bool = false
    var isSample: Bool = false
    var deletedAt: Date?
    /// The miles include the return leg (doubled when it was turned on).
    var roundTrip: Bool = false

    /// Phase 6 suggestion. While the drive is Unsorted these hold what the rules propose;
    /// one tap on Confirm applies them. `autoSorted` marks a drive the rules sorted on their own.
    var suggestedClassificationRaw: String = ""
    var suggestedPurposeName: String = ""
    var suggestedClientName: String = ""
    var suggestionReason: String = ""
    var suggestionConfidence: Double = 0
    var autoSorted: Bool = false

    var purpose: Purpose?
    var vehicle: Vehicle?
    var client: Client?
    var startPlace: Place?
    var endPlace: Place?
    @Relationship(deleteRule: .cascade) var route: Route?
    @Relationship(deleteRule: .cascade, inverse: \Expense.drive) var expenses: [Expense] = []

    var classification: Classification {
        get { Classification(rawValue: classificationRaw) ?? .unsorted }
        set { classificationRaw = newValue.rawValue }
    }

    /// A proposal is waiting for a tap.
    var hasSuggestion: Bool { classification == .unsorted && !suggestedClassificationRaw.isEmpty }

    func clearSuggestion() {
        suggestedClassificationRaw = ""
        suggestedPurposeName = ""
        suggestedClientName = ""
        suggestionReason = ""
        suggestionConfidence = 0
        autoSorted = false
    }

    var value: Double { classification == .business ? miles * MileageRates.rate(on: startDate) : 0 }

    /// Expenses by kind, legacy Phase 1 parking and tolls fields included.
    var expenseTotals: ExpenseTotals {
        var items = expenses.map { ExpenseItem(kind: $0.kind.category, amount: $0.amount) }
        if parking > 0 { items.append(ExpenseItem(kind: .parking, amount: parking)) }
        if tolls > 0 { items.append(ExpenseItem(kind: .toll, amount: tolls)) }
        return ExpenseTotals.of(items)
    }

    init(startDate: Date, endDate: Date, startName: String, endName: String, miles: Double) {
        self.startDate = startDate
        self.endDate = endDate
        self.startName = startName
        self.endName = endName
        self.miles = miles
    }
}


enum Fmt {
    static func miles(_ m: Double) -> String { String(format: "%.1f", m) }
    static func money(_ v: Double) -> String { v.formatted(.currency(code: "USD")) }
}
