import SwiftUI
import SwiftData

/// What the sorting rules propose for a drive, why, and a one-tap Confirm.
struct SuggestionStrip: View {
    let drive: Drive
    @Environment(\.modelContext) private var ctx
    @State private var confirmed = 0

    private var kind: Classification { Classification(rawValue: drive.suggestedClassificationRaw) ?? .business }

    private var title: String {
        var t = kind.label
        if !drive.suggestedPurposeName.isEmpty, drive.suggestedPurposeName != kind.label { t += " · \(drive.suggestedPurposeName)" }
        if !drive.suggestedClientName.isEmpty { t += " · \(drive.suggestedClientName)" }
        return t
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(kind.color)
                .symbolEffect(.bounce, value: confirmed)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(GBType.text(.footnote, .semibold))
                    .foregroundStyle(GB.paper)
                    .lineLimit(1)
                Text(drive.suggestionReason)
                    .font(GBType.text(.caption))
                    .foregroundStyle(GB.mute)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Confirm", action: confirm)
                .font(GBType.text(.footnote, .bold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .foregroundStyle(GB.asphalt)
                .background(kind.color, in: Capsule())
                .contentShape(Capsule())
                .buttonStyle(.plain)
                .accessibilityLabel("Confirm \(title), \(drive.suggestionReason)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(GB.raised.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
        .sensoryFeedback(.success, trigger: confirmed)
    }

    private func confirm() {
        confirmed += 1
        withAnimation(GBMotion.move) {
            EditHistory.shared.perform("Confirmed suggestion", [drive]) { Store.accept(drive, in: ctx) }
        }
    }
}
