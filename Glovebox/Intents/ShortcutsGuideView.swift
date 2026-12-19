import SwiftUI

/// Short guide for the Shortcuts automation that starts a drive when the phone joins the car.
struct ShortcutsGuideView: View {
    private let steps: [(String, String)] = [
        ("Open the Shortcuts app", "It comes with iPhone. Go to the Automation tab and tap New Automation (the + button)."),
        ("Pick the trigger", "Choose CarPlay to start when the phone connects to CarPlay. For a car without CarPlay choose Bluetooth and tick your car's stereo. Set it to Run Immediately, so it never asks."),
        ("Add the action", "Tap New Blank Automation, then Add Action, search for Glovebox and pick Start drive."),
        ("Do the same to end it (optional)", "Make a second automation with the same trigger set to Is Disconnected, with the action End drive. Glovebox also ends a drive by itself a few minutes after you stop, so this just ends it sooner."),
        ("Try it", "Connect to the car. The drive should appear on the Lock Screen and in the Dynamic Island within a few seconds.")
    ]

    var body: some View {
        List {
            Section {
                Text("A drive that starts when you get in your car is logged from the first foot, and rides in other people's cars never get logged.")
                    .font(GBType.text(.footnote)).foregroundStyle(GB.mute)
            }
            .listRowBackground(Color.card)
            Section("Steps") {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)").font(GBType.display(17, .extraBold)).foregroundStyle(Color.businessBright).frame(width: 18)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.0).font(GBType.text(.subheadline, .semibold))
                            Text(step.1).font(GBType.text(.footnote)).foregroundStyle(GB.mute)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .listRowBackground(Color.card)
            Section("Good to know") {
                Text("Mark business is also an action. Add it to the same automation if every drive in this car is business.")
                Text("Turn the live card off in Settings if you don't want it. Tracking keeps running either way.")
                Text("Glovebox can't start the live card on its own for a drive it finds in the background. You get a notification instead; tap it to open the live drive.")
            }
            .font(GBType.text(.footnote))
            .listRowBackground(Color.card)

            Section("Ask Siri") {
                Text("\u{201C}Glovebox miles this month\u{201D} answers with this month's miles, the business share and what it's worth.")
                Text("\u{201C}What was my last drive in Glovebox?\u{201D} says how far it was, where it went and whether it's sorted.")
                Text("\u{201C}Start a drive in Glovebox\u{201D} and \u{201C}End my drive in Glovebox\u{201D} work hands-free too.")
            }
            .font(GBType.text(.footnote))
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("Start from your car")
        .navigationBarTitleDisplayMode(.inline)
    }
}
