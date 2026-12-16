import Foundation

// Pure math behind the Summaries tab: miles and value per week or month, business versus
// personal, and miles by purpose.

enum SummaryGranularity: String, CaseIterable, Identifiable {
    case week, month
    var id: String { rawValue }
    var component: Calendar.Component { self == .week ? .weekOfYear : .month }
}

struct SummaryBucket: Equatable {
    var start: Date
    var end: Date
    var businessMiles = 0.0
    var personalMiles = 0.0
    var unsortedMiles = 0.0
    /// Dollars: business miles times the rate of each drive's date.
    var value = 0.0

    var miles: Double { businessMiles + personalMiles + unsortedMiles }
}

struct PurposeMiles: Equatable {
    var name: String
    var kind: LogKind
    var miles: Double
}

enum Summary {
    /// The last `count` weeks or months ending with the current one, oldest first, empty ones
    /// included so a chart has no gaps. A drive counts in the bucket its start time falls in.
    static func buckets(_ drives: [LogDrive], by granularity: SummaryGranularity, count: Int,
                        now: Date = .now, calendar: Calendar = .current) -> [SummaryBucket] {
        guard count > 0, let current = calendar.dateInterval(of: granularity.component, for: now) else { return [] }
        var buckets: [SummaryBucket] = []
        for back in stride(from: count - 1, through: 0, by: -1) {
            guard let start = calendar.date(byAdding: granularity.component, value: -back, to: current.start),
                  let end = calendar.date(byAdding: granularity.component, value: 1, to: start) else { continue }
            buckets.append(SummaryBucket(start: start, end: end))
        }
        guard let first = buckets.first?.start, let lastEnd = buckets.last?.end else { return [] }

        for d in drives where d.startDate >= first && d.startDate < lastEnd {
            guard let i = buckets.firstIndex(where: { d.startDate >= $0.start && d.startDate < $0.end }) else { continue }
            switch d.kind {
            case .business:
                buckets[i].businessMiles += d.miles
                buckets[i].value += d.miles * MileageRates.rate(on: d.startDate, calendar: calendar)
            case .personal: buckets[i].personalMiles += d.miles
            case .unsorted: buckets[i].unsortedMiles += d.miles
            }
        }
        return buckets
    }

    /// Sum of buckets.
    static func total(_ buckets: [SummaryBucket]) -> SummaryBucket {
        var t = SummaryBucket(start: buckets.first?.start ?? .distantPast, end: buckets.last?.end ?? .distantPast)
        for b in buckets {
            t.businessMiles += b.businessMiles
            t.personalMiles += b.personalMiles
            t.unsortedMiles += b.unsortedMiles
            t.value += b.value
        }
        return t
    }

    /// Miles per purpose in the range, biggest first. Drives with no purpose are filed under
    /// their type ("Business", "Personal", "Unsorted").
    static func milesByPurpose(_ drives: [LogDrive], in range: ReportRange) -> [PurposeMiles] {
        var byName: [String: PurposeMiles] = [:]
        for d in drives where range.contains(d.startDate) {
            let name = d.purpose.isEmpty ? d.kind.label : d.purpose
            var p = byName[name] ?? PurposeMiles(name: name, kind: d.kind, miles: 0)
            p.miles += d.miles
            byName[name] = p
        }
        return byName.values.sorted { $0.miles == $1.miles ? $0.name < $1.name : $0.miles > $1.miles }
    }
}
