import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private func milesText(_ m: Double) -> String { String(format: "%.1f", m) }
private func moneyText(_ v: Double) -> String { String(format: "$%.2f", v) }

/// "$3.19" in green once marked business, otherwise "$3.19 if business" in grey.
private struct ValueText: View {
    let state: DriveActivityAttributes.ContentState
    var size: CGFloat = 15
    var body: some View {
        HStack(spacing: 4) {
            Text(moneyText(state.value))
                .font(GBType.figure(size))
                .foregroundStyle(state.business ? GB.greenInk : GB.fog)
                .contentTransition(.numericText(value: state.value))
            if !state.business {
                Text("if business").font(GBType.text(.caption)).foregroundStyle(GB.mute)
            }
        }
        .lineLimit(1)
    }
}

/// Green dot with a car: the comp's "driving" badge.
private struct DrivingBadge: View {
    var body: some View {
        Image(systemName: "car.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(GB.asphalt)
            .frame(width: 28, height: 28)
            .background(GB.greenInk, in: Circle())
    }
}

/// End drive (paper) and Mark business (green), as in the comp.
private struct DriveButtons: View {
    let state: DriveActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 8) {
            Button(intent: EndDriveIntent()) {
                Text("End drive")
                    .font(GBType.text(.subheadline, .bold))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(GB.paper, in: Capsule())
                    .foregroundStyle(GB.asphalt)
            }
            .buttonStyle(.plain)
            if state.business {
                Label("Business", systemImage: "checkmark")
                    .font(GBType.text(.subheadline, .bold))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(GB.green.opacity(0.35), in: Capsule())
                    .foregroundStyle(GB.greenInk)
            } else {
                Button(intent: MarkBusinessIntent()) {
                    Text("Mark business")
                        .font(GBType.text(.subheadline, .bold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(GB.green, in: Capsule())
                        .foregroundStyle(GB.paper)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// "Driving · 12:04" with "since 3:37 PM" under it.
private struct DrivingHeader: View {
    let context: ActivityViewContext<DriveActivityAttributes>
    var body: some View {
        HStack(spacing: 10) {
            DrivingBadge()
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("Driving ·").font(GBType.text(.subheadline, .bold)).foregroundStyle(GB.paper)
                    Text(context.attributes.startedAt, style: .timer)
                        .font(GBType.figure(14))
                        .foregroundStyle(GB.paper)
                        .frame(maxWidth: 70, alignment: .leading)
                }
                Text("since \(context.attributes.startedAt.formatted(date: .omitted, time: .shortened))")
                    .font(GBType.text(.caption))
                    .foregroundStyle(GB.mute)
            }
        }
    }
}

/// Lock Screen card (also what shows on the CarPlay screen).
private struct LockScreenCard: View {
    let context: ActivityViewContext<DriveActivityAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DrivingHeader(context: context)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(milesText(context.state.miles))
                    .font(GBType.figure(40))
                    .foregroundStyle(GB.paper)
                    .contentTransition(.numericText(value: context.state.miles))
                Text("mi").font(GBType.display(16, .bold)).foregroundStyle(GB.mute)
                Spacer()
                ValueText(state: context.state, size: 17)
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
                .activityBackgroundTint(GB.asphalt)
                .activitySystemActionForegroundColor(GB.paper)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    DrivingHeader(context: context)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    EmptyView()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(milesText(context.state.miles))
                                .font(GBType.figure(34))
                                .foregroundStyle(GB.paper)
                                .contentTransition(.numericText(value: context.state.miles))
                            Text("mi").font(GBType.display(14, .bold)).foregroundStyle(GB.mute)
                            Spacer()
                            ValueText(state: context.state, size: 16)
                        }
                        DriveButtons(state: context.state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 5) {
                    Circle().fill(GB.greenInk).frame(width: 8, height: 8)
                    Text(milesText(context.state.miles))
                        .font(GBType.figure(14))
                        .foregroundStyle(GB.paper)
                        .contentTransition(.numericText(value: context.state.miles))
                    Text("mi").font(GBType.text(.caption2, .semibold)).foregroundStyle(GB.mute)
                }
            } compactTrailing: {
                Text(moneyText(context.state.value))
                    .font(GBType.figure(13))
                    .foregroundStyle(context.state.business ? GB.greenInk : GB.fog)
                    .contentTransition(.numericText(value: context.state.value))
            } minimal: {
                Image(systemName: "car.fill").foregroundStyle(GB.greenInk)
            }
            .keylineTint(GB.greenInk)
        }
    }
}
