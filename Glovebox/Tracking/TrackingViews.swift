import SwiftUI

extension TripPhase {
    var label: String {
        switch self {
        case .idle: return "Waiting for a drive"
        case .probing: return "Checking for a drive"
        case .driving: return "Recording a drive"
        }
    }
}

extension HealthIssue.Fix {
    var label: String {
        switch self {
        case .askPermission: return "Allow"
        case .openSettings: return "Open Settings"
        case .dismissForceQuit: return "Got it"
        case .noFix: return ""
        }
    }
}

/// Shown on the drive lists when tracking is off or something needs a look.
struct TrackingBanner: View {
    @ObservedObject private var tracker = DriveTracker.shared

    var body: some View {
        if let issue = tracker.health.first(where: { $0.blocking || $0.id == "forcequit" }) {
            NavigationLink { TrackingView() } label: {
                HStack(spacing: 10) {
                    Image(systemName: issue.blocking ? "location.slash.fill" : "exclamationmark.triangle.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(issue.blocking ? "Tracking is off" : issue.title).font(GBType.text(.subheadline, .bold))
                        Text(issue.blocking ? issue.title : "Drives may be missing. Tap for details.").font(GBType.text(.caption))
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(GBType.text(.caption))
                }
                .foregroundStyle(Color.asphalt)
                .padding(12)
                .background(Color.personal, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .padding(.horizontal).padding(.top, 8)
        } else if tracker.phase == .driving {
            NavigationLink { TrackingView() } label: {
                HStack {
                    Image(systemName: "car.fill")
                    Text("Driving now").font(GBType.text(.subheadline, .bold))
                    Spacer()
                    Text("\(Fmt.miles(tracker.liveMiles)) mi").font(GBType.display(17, .extraBold))
                }
                .foregroundStyle(Color.paper)
                .padding(12)
                .background(Color.business, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .padding(.horizontal).padding(.top, 8)
        }
    }
}

struct TrackingView: View {
    @ObservedObject private var tracker = DriveTracker.shared

    var body: some View {
        List {
            Section("Status") {
                LabeledContent("Automatic tracking", value: tracker.trackingOn ? "On" : "Off")
                LabeledContent("Right now", value: tracker.phase.label)
                if tracker.phase == .driving {
                    LabeledContent("This drive", value: "\(Fmt.miles(tracker.liveMiles)) mi")
                }
                if let a = tracker.lastFixAccuracy {
                    LabeledContent("Last GPS fix", value: "±\(Int(a)) m")
                }
                if let saved = tracker.lastDriveSaved {
                    LabeledContent("Last drive saved", value: saved.formatted(date: .abbreviated, time: .shortened))
                }
            }
            .listRowBackground(Color.card)

            if tracker.health.isEmpty {
                Section {
                    Text("Everything Glovebox needs is on: Always location, Precise Location and Motion & Fitness. Leave the app in the background; don't swipe it away.")
                        .font(GBType.text(.footnote)).foregroundStyle(GB.mute)
                }
                .listRowBackground(Color.card)
            } else {
                Section("Needs attention") {
                    ForEach(tracker.health) { issue in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(issue.title, systemImage: issue.blocking ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                                .font(GBType.text(.subheadline, .semibold))
                                .foregroundStyle(issue.blocking ? Color.red : Color.personal)
                            Text(issue.detail).font(GBType.text(.footnote)).foregroundStyle(GB.mute)
                            if issue.fix != .noFix {
                                Button(issue.fix.label) { tracker.fix(issue) }
                                    .font(GBType.text(.footnote, .semibold))
                                    .buttonStyle(.borderless)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listRowBackground(Color.card)
            }

            Section {
                if tracker.phase == .driving {
                    Button("End this drive now") { tracker.endDriveNow() }
                } else {
                    Button("Start a drive now") { tracker.startDriveNow() }
                }
                NavigationLink("Debug log") { DebugLogView() }
            } header: {
                Text("Testing")
            } footer: {
                Text("Drives start and end on their own. These buttons are for testing.")
            }
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("Tracking")
        .onAppear { tracker.refreshHealth() }
    }
}

struct DebugLogView: View {
    @ObservedObject private var log = DebugLog.shared
    @ObservedObject private var tracker = DriveTracker.shared

    var body: some View {
        List {
            Section {
                Text(tracker.stateSummary).font(GBType.figure(12, bold: false))
            }
            .listRowBackground(Color.card)
            Section("Newest first") {
                ForEach(Array(log.lines.reversed().enumerated()), id: \.offset) { item in
                    Text(item.element).font(GBType.figure(11, bold: false))
                }
            }
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("Debug log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: log.fileURL) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Export log")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Clear log", role: .destructive) { log.clear() }
            }
        }
    }
}
