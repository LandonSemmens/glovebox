import SwiftUI

/// Shown at the top of To sort while a drive is being recorded: the route drawing itself on a
/// live map, miles and value ticking up, End drive and Business. Tap the map for full screen.
struct LiveDriveCard: View {
    @ObservedObject private var tracker = DriveTracker.shared
    @State private var showFull = false
    @Namespace private var zoom

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { showFull = true } label: {
                LiveRouteMap(points: tracker.liveRoute)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(GB.paper)
                            .frame(width: 32, height: 32)
                            .background(GB.night.opacity(0.75), in: Circle())
                            .padding(8)
                    }
            }
            .buttonStyle(PressableCardStyle())
            .matchedTransitionSource(id: "live", in: zoom)
            .accessibilityLabel("Live map. Opens full screen")

            LiveDriveFigures(tracker: tracker, big: false)
            LiveDriveButtons(tracker: tracker)
        }
        .padding(14)
        .background(GB.card, in: RoundedRectangle(cornerRadius: GBMetric.cardRadius))
        .fullScreenCover(isPresented: $showFull) {
            LiveDriveScreen()
                .navigationTransition(.zoom(sourceID: "live", in: zoom))
        }
    }
}

/// "Driving · 12 min", the miles, and what the drive is worth.
struct LiveDriveFigures: View {
    @ObservedObject var tracker: DriveTracker
    var big = false

    private var value: Double { tracker.liveMiles * MileageRates.rate(on: .now) }

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    PulseDot()
                    TimelineView(.periodic(from: .now, by: 15)) { ctx in
                        Text("Driving · \(minutes(at: ctx.date))")
                            .font(GBType.text(.footnote, .semibold))
                            .foregroundStyle(GB.fog)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(tracker.liveMiles, format: .number.precision(.fractionLength(1)))
                        .font(GBType.figure(big ? 52 : 34))
                        .foregroundStyle(GB.paper)
                        .contentTransition(.numericText(value: tracker.liveMiles))
                        .animation(GBMotion.move, value: tracker.liveMiles)
                    Text("mi").font(GBType.display(big ? 20 : 15, .bold)).foregroundStyle(GB.mute)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value, format: .currency(code: "USD"))
                    .font(GBType.figure(big ? 26 : 20))
                    .foregroundStyle(tracker.markedBusiness ? GB.greenInk : GB.paper)
                    .contentTransition(.numericText(value: value))
                    .animation(GBMotion.move, value: value)
                Text(tracker.markedBusiness ? "business" : "if business")
                    .font(GBType.text(.caption))
                    .foregroundStyle(GB.mute)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func minutes(at now: Date) -> String {
        guard let start = tracker.driveStartedAt else { return "just started" }
        let m = max(0, Int(now.timeIntervalSince(start) / 60))
        return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }
}

/// End drive, and Business (marks the drive as business when it is saved).
struct LiveDriveButtons: View {
    @ObservedObject var tracker: DriveTracker

    var body: some View {
        HStack(spacing: 10) {
            Button("End drive") { tracker.endDriveNow() }
                .buttonStyle(PrimaryButtonStyle())
            Button { tracker.markBusinessNow() } label: {
                Label(tracker.markedBusiness ? "Business" : "Mark business",
                      systemImage: tracker.markedBusiness ? "checkmark" : "briefcase.fill")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(SecondaryButtonStyle(ink: tracker.markedBusiness ? GB.greenInk : GB.paper))
            .disabled(tracker.markedBusiness)
            .sensoryFeedback(.success, trigger: tracker.markedBusiness)
        }
    }
}
