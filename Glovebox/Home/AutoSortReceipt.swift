import SwiftUI
import SwiftData

/// "Sorted for you · 3": drives the rules sorted on their own since you last looked (at most a
/// week back), each with why, and a button that sends it back to To sort. "Looks right" clears it.
struct AutoSortReceipt: View {
    static let reviewedKey = "autosort.reviewedThrough"
    static let shownRows = 5

    /// Every live drive (the parent's query).
    let drives: [Drive]
    @Environment(\.modelContext) private var ctx
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AutoSortReceipt.reviewedKey) private var reviewedThrough: Double = 0
    @State private var cleared = 0

    static func pending(_ drives: [Drive], reviewedThrough: Double, now: Date = .now) -> [Drive] {
        let since = max(reviewedThrough, now.addingTimeInterval(-7 * 86_400).timeIntervalSince1970)
        return drives.filter {
            $0.autoSorted && $0.classification != .unsorted && $0.startDate.timeIntervalSince1970 > since
        }
    }

    var body: some View {
        let list = Self.pending(drives, reviewedThrough: reviewedThrough)
        let rows = Array(list.prefix(Self.shownRows))
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(GB.greenInk)
                    Text("Sorted for you · \(list.count)")
                        .font(GBType.text(.subheadline, .semibold))
                        .foregroundStyle(GB.paper)
                        .contentTransition(.numericText(value: Double(list.count)))
                    Spacer(minLength: 8)
                    Button("Looks right") {
                        cleared += 1
                        withAnimation(GBMotion.pick(GBMotion.move, reduce: reduceMotion)) {
                            reviewedThrough = Date.now.timeIntervalSince1970
                        }
                    }
                    .font(GBType.text(.subheadline, .bold))
                    .foregroundStyle(GB.greenInk)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)

                ForEach(rows) { d in
                    ReceiptRow(drive: d) {
                        withAnimation(GBMotion.pick(GBMotion.move, reduce: reduceMotion)) { QuickSort.unsort([d], ctx) }
                    }
                    if d.persistentModelID != rows.last?.persistentModelID {
                        Rectangle().fill(GB.line).frame(height: 1).padding(.leading, 14)
                    }
                }
                if list.count > rows.count {
                    Text("And \(list.count - rows.count) more in Drives.")
                        .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                        .padding(.horizontal, 14).padding(.bottom, 10)
                }
            }
            .padding(.bottom, 4)
            .background(GB.card, in: RoundedRectangle(cornerRadius: GBMetric.cardRadius))
            .sensoryFeedback(.success, trigger: cleared)
            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
        }
    }
}

private struct ReceiptRow: View {
    let drive: Drive
    let sendBack: () -> Void

    private var kindColor: Color { drive.classification == .business ? GB.greenInk : GB.yellow }

    /// "Tue 8:07 AM · Home → Office · Frequent route"
    private var detail: String {
        let when = drive.startDate.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        let route = [drive.startName, drive.endName].filter { !$0.isEmpty }.joined(separator: " → ")
        return [when, route, drive.suggestionReason].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: drive.persistentModelID) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: drive.classification.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(kindColor)
                        Text(drive.purpose?.name ?? drive.classification.label)
                            .font(GBType.text(.subheadline, .semibold))
                            .foregroundStyle(GB.paper)
                            .lineLimit(1)
                        Text("\(Fmt.miles(drive.miles)) mi")
                            .font(GBType.figure(12))
                            .foregroundStyle(GB.fog)
                    }
                    Text(detail)
                        .font(GBType.text(.caption))
                        .foregroundStyle(GB.mute)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button("Not right", action: sendBack)
                .font(GBType.text(.caption, .bold))
                .foregroundStyle(GB.fog)
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .background(GB.raised, in: Capsule())
                .accessibilityLabel("Send back to To sort")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }
}
