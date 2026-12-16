import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private extension Color {
    static let gbAsphalt = Color(red: 0x17 / 255, green: 0x19 / 255, blue: 0x1C / 255)
    static let gbCard = Color(red: 0x24 / 255, green: 0x28 / 255, blue: 0x2D / 255)
    static let gbGreen = Color(red: 0x2F / 255, green: 0xAE / 255, blue: 0x7C / 255)
    static let gbPaper = Color(red: 0xF3 / 255, green: 0xF5 / 255, blue: 0xF1 / 255)
}

private func milesText(_ m: Double) -> String { String(format: "%.1f", m) }
private func moneyText(_ v: Double) -> String { String(format: "$%.2f", v) }

private struct ValueText: View {
    let state: DriveActivityAttributes.ContentState
    var body: some View {
        if state.business {
            Text(moneyText(state.value)).foregroundStyle(Color.gbGreen)
        } else {
            Text("\(moneyText(state.value)) if business").foregroundStyle(.secondary)
        }
    }
}

private struct DriveButtons: View {
    let state: DriveActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 10) {
            if state.business {
                Label("Business", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(Color.gbGreen.opacity(0.25), in: Capsule())
                    .foregroundStyle(Color.gbGreen)
            } else {
                Button(intent: MarkBusinessIntent()) {
                    Label("Mark business", systemImage: "briefcase.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Color.gbGreen, in: Capsule())
                        .foregroundStyle(Color.gbAsphalt)
                }
                .buttonStyle(.plain)
            }
            Button(intent: EndDriveIntent()) {
                Label("End drive", systemImage: "flag.checkered")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(Color.gbCard, in: Capsule())
                    .foregroundStyle(Color.gbPaper)
            }
            .buttonStyle(.plain)
        }
    }
}

/// Lock Screen card (also what shows on the CarPlay screen).
private struct LockScreenCard: View {
    let context: ActivityViewContext<DriveActivityAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label("Driving", systemImage: "car.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.gbGreen)
                Spacer()
                Text(context.attributes.startedAt, style: .timer)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 80, alignment: .trailing)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(milesText(context.state.miles))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.gbPaper)
                Text("mi").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                ValueText(state: context.state).font(.subheadline.weight(.semibold))
            }
            DriveButtons(state: context.state)
        }
        .padding(16)
    }
}

struct DriveLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DriveActivityAttributes.self) { context in
            LockScreenCard(context: context)
                .activityBackgroundTint(Color.gbAsphalt)
                .activitySystemActionForegroundColor(Color.gbPaper)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(milesText(context.state.miles))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("mi").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.attributes.startedAt, style: .timer)
                            .font(.subheadline.monospacedDigit())
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 70, alignment: .trailing)
                        ValueText(state: context.state).font(.caption)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DriveButtons(state: context.state)
                }
            } compactLeading: {
                Image(systemName: "car.fill").foregroundStyle(Color.gbGreen)
            } compactTrailing: {
                Text("\(milesText(context.state.miles)) mi")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            } minimal: {
                Image(systemName: "car.fill").foregroundStyle(Color.gbGreen)
            }
            .keylineTint(Color.gbGreen)
        }
    }
}
