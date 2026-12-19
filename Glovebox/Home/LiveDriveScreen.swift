import SwiftUI

/// Full-screen live map while driving: the route builds as you go and the camera follows the car.
/// Drag the map to look around; Follow brings it back to the car.
struct LiveDriveScreen: View {
    @ObservedObject private var tracker = DriveTracker.shared
    @Environment(\.dismiss) private var dismiss
    @State private var following = true

    var body: some View {
        ZStack(alignment: .bottom) {
            LiveRouteMap(points: tracker.liveRoute, interactive: true, distance: 1200, following: $following)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                HStack {
                    Spacer()
                    if !following {
                        Button { following = true } label: {
                            Label("Follow", systemImage: "location.fill")
                                .font(GBType.text(.subheadline, .semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .foregroundStyle(GB.asphalt)
                                .background(GB.paper, in: Capsule())
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                VStack(spacing: 14) {
                    LiveDriveFigures(tracker: tracker, big: true)
                    LiveDriveButtons(tracker: tracker)
                }
                .padding(16)
                .background(GB.card, in: RoundedRectangle(cornerRadius: 26))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .animation(GBMotion.tap, value: following)
        }
        .overlay(alignment: .topLeading) {
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(GB.paper)
                .frame(width: 44, height: 44)
                .background(GB.night.opacity(0.8), in: Circle())
                .padding(.leading, 16)
                .padding(.top, 8)
        }
        .background(GB.asphalt)
        .preferredColorScheme(.dark)
        .onChange(of: tracker.phase) { _, phase in
            if phase != .driving { dismiss() }
        }
    }
}
