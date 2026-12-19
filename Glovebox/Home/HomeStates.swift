import SwiftUI
import SwiftData

/// Shown above the drives when tracking is off or something needs a look. Opens Tracking.
struct TrackingIssueBanner: View {
    @ObservedObject private var tracker = DriveTracker.shared

    var body: some View {
        if let issue = tracker.health.first(where: { $0.blocking || $0.id == "forcequit" }) {
            NavigationLink { TrackingView() } label: {
                HStack(spacing: 12) {
                    Image(systemName: issue.blocking ? "location.slash.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .symbolEffect(.pulse, options: .repeating)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(issue.blocking ? "Tracking is off" : issue.title)
                            .font(GBType.text(.subheadline, .bold))
                        Text(issue.blocking ? issue.title : "Drives may be missing. Tap for details.")
                            .font(GBType.text(.caption))
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                }
                .foregroundStyle(GB.asphalt)
                .padding(14)
                .background(GB.yellow, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(PressableCardStyle())
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// To sort is empty: either everything has a purpose, or there are no drives at all yet.
struct AllSortedState: View {
    let hasAnyDrives: Bool
    var onAdd: () -> Void
    @Environment(\.modelContext) private var ctx
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(GB.green.opacity(hasAnyDrives ? 1 : 0)).frame(width: 64, height: 64)
                Circle().strokeBorder(GB.line, lineWidth: hasAnyDrives ? 0 : 2).frame(width: 64, height: 64)
                Image(systemName: hasAnyDrives ? "checkmark" : "car.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(hasAnyDrives ? GB.paper : GB.mute)
                    .symbolEffect(.bounce, value: appeared)
            }
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(hasAnyDrives ? "All sorted" : "No drives yet")
                    .font(GBType.display(24, .extraBold))
                    .foregroundStyle(GB.paper)
                Text(hasAnyDrives
                     ? "Every drive has a purpose. New drives land here when you park."
                     : "Glovebox logs a drive on its own once you start moving. You can also add one by hand, or load sample drives to look around.")
                    .font(GBType.text(.subheadline))
                    .foregroundStyle(GB.mute)
                    .multilineTextAlignment(.center)
            }
            if !hasAnyDrives {
                HStack(spacing: 10) {
                    Button("Add a drive", action: onAdd).buttonStyle(PrimaryButtonStyle())
                    Button("Sample drives") { Task { await SampleDrives.load(ctx) } }
                        .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .background(GB.card, in: RoundedRectangle(cornerRadius: GBMetric.cardRadius))
        .onAppear { appeared = true }
    }
}

/// A row that confirms every waiting suggestion at once.
struct ConfirmAllButton: View {
    let drives: [Drive]
    @Environment(\.modelContext) private var ctx
    @State private var done = 0

    var body: some View {
        Button(action: confirmAll) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(GB.greenInk)
                Text("Confirm \(drives.count) suggestions")
                    .font(GBType.text(.subheadline, .semibold))
                    .foregroundStyle(GB.paper)
                Spacer()
                Image(systemName: "checkmark.circle.fill").foregroundStyle(GB.greenInk)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(GB.card, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableCardStyle())
        .sensoryFeedback(.success, trigger: done)
        .accessibilityLabel("Confirm all \(drives.count) suggestions")
    }

    private func confirmAll() {
        let batch = drives
        done += 1
        withAnimation(GBMotion.move) {
            EditHistory.shared.perform("Confirmed \(batch.count) suggestions", batch) {
                for d in batch { Store.accept(d, in: ctx) }
            }
        }
    }
}
