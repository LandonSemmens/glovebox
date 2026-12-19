import Foundation

/// What Siri says for "miles this month" and "my last drive", built from the widget snapshot
/// so it matches the widgets exactly.
enum SpokenSummary {
    static func miles(_ m: Double) -> String {
        let r = (m * 10).rounded() / 10
        let text = r == r.rounded() ? String(format: "%.0f", r) : String(format: "%.1f", r)
        return text == "1" ? "1 mile" : "\(text) miles"
    }

    static func money(_ v: Double) -> String { String(format: "$%.2f", v) }

    static func month(_ s: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String {
        let m = s.month(containing: now, calendar: calendar)
        var parts: [String] = []
        if m.miles < 0.05 {
            parts.append("No drives logged yet this month.")
        } else if m.businessMiles >= 0.05 {
            parts.append("This month you've driven \(miles(m.miles)), \(miles(m.businessMiles)) of it for business, worth \(money(m.value)).")
        } else {
            parts.append("This month you've driven \(miles(m.miles)), none of it sorted as business yet.")
        }
        parts.append(waiting(s))
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func lastDrive(_ s: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String {
        guard let d = s.lastDrive else { return "Glovebox hasn't logged a drive yet." }
        let route: String
        switch (d.startName.isEmpty, d.endName.isEmpty) {
        case (false, false): route = " from \(d.startName) to \(d.endName)"
        case (true, false): route = " to \(d.endName)"
        default: route = ""
        }
        let ago = RelativeDateTimeFormatter().localizedString(for: d.endDate, relativeTo: now)
        let kind: String
        switch d.classification {
        case "business": kind = "It's sorted as business, worth \(money(d.value))."
        case "personal": kind = "It's sorted as personal."
        default: kind = "It isn't sorted yet."
        }
        return "Your last drive was \(miles(d.miles))\(route), ending \(ago). \(kind)"
    }

    static func waiting(_ s: WidgetSnapshot) -> String {
        switch s.unsortedCount {
        case 0: return ""
        case 1: return "1 drive is waiting to be sorted."
        default: return "\(s.unsortedCount) drives are waiting to be sorted."
        }
    }
}
