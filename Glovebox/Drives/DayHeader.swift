import SwiftUI
import SwiftData

struct DayGroup: Identifiable {
    let day: Date
    let drives: [Drive]
    var id: Date { day }
    var miles: Double { drives.map(\.miles).reduce(0, +) }
    var value: Double { drives.map(\.value).reduce(0, +) }
    var unsorted: [Drive] { drives.filter { $0.classification == .unsorted } }

    /// Days newest first, each day's drives in the order given.
    static func split(_ drives: [Drive], calendar: Calendar = .current) -> [DayGroup] {
        let grouped = Dictionary(grouping: drives) { calendar.startOfDay(for: $0.startDate) }
        return grouped.keys.sorted(by: >).map { DayGroup(day: $0, drives: grouped[$0] ?? []) }
    }
}

/// "TUE, DEC 16 · 3" with the day's miles and business value, pinned while scrolling. When the
/// day has drives to sort, a menu sorts all of them at once.
struct DayHeader: View {
    let group: DayGroup
    @Environment(\.modelContext) private var ctx
    @State private var sorted = 0

    private var title: String {
        let cal = Calendar.current
        if cal.isDateInToday(group.day) { return "Today" }
        if cal.isDateInYesterday(group.day) { return "Yesterday" }
        return group.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var body: some View {
        let waiting = group.unsorted
        let suggested = waiting.filter(\.hasSuggestion)
        HStack(alignment: .center, spacing: 8) {
            Text(title).gbLabel(12, color: GB.fog)
            Text("· \(group.drives.count)").gbLabel(12)
            Spacer(minLength: 8)
            Text("\(Fmt.miles(group.miles)) mi").font(GBType.figure(13)).foregroundStyle(GB.fog)
            if group.value > 0 {
                Text(Fmt.money(group.value)).font(GBType.figure(13)).foregroundStyle(GB.greenInk)
            }
            if !waiting.isEmpty {
                Menu {
                    let what = waiting.count == 1 ? "it" : "all \(waiting.count)"
                    Button("Sort \(what) as Business", systemImage: Classification.business.symbol) {
                        sorted += 1
                        QuickSort.sort(waiting, as: .business, ctx)
                    }
                    Button("Sort \(what) as Personal", systemImage: Classification.personal.symbol) {
                        sorted += 1
                        QuickSort.sort(waiting, as: .personal, ctx)
                    }
                    if !suggested.isEmpty {
                        Button(suggested.count == 1 ? "Confirm the suggestion" : "Confirm \(suggested.count) suggestions",
                               systemImage: "sparkles") {
                            sorted += 1
                            QuickSort.confirm(suggested, ctx)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(waiting.count == group.drives.count ? "Sort day" : "\(waiting.count) to sort")
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .font(GBType.text(.caption, .bold))
                    .foregroundStyle(GB.asphalt)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(GB.yellow, in: Capsule())
                    .contentShape(Capsule())
                }
                .accessibilityLabel("Sort the \(waiting.count) unsorted drives from \(title)")
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(GB.asphalt)
        .sensoryFeedback(.success, trigger: sorted)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
    }
}
