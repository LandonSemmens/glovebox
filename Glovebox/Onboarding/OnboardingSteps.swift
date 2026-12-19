import Foundation

/// First-launch walk-through state. While `isDone` is false the app does not raise its own
/// notification and motion prompts, so iOS never asks before the walk-through explains why.
enum Onboarding {
    static let doneKey = "onboarding.done"
    static var isDone: Bool { UserDefaults.standard.bool(forKey: doneKey) }
}

/// One page of the walk-through.
struct OnboardingStep {
    enum Art { case welcome, swipe, location, motion, notifications, later, healthy }
    enum Permission { case none, location, motion, notifications }

    let art: Art
    let title: String
    let paragraphs: [String]
    /// What stops working without it.
    var without: String? = nil
    var permission: Permission = .none
}

extension OnboardingStep {
    static let all: [OnboardingStep] = [
        OnboardingStep(art: .welcome, title: "Every drive, logged",
                       paragraphs: ["Glovebox notices when you drive, records the route and works out what the miles are worth at the IRS rate.",
                                    "Everything stays on this phone. No account, no server, no ads."]),
        OnboardingStep(art: .swipe, title: "Sort with a swipe",
                       paragraphs: ["New drives wait in To sort. Swipe right for Business, left for Personal. Try it on the card above.",
                                    "Glovebox learns your places and work hours, so most drives come with a suggestion you confirm in one tap."]),
        OnboardingStep(art: .location, title: "Location: Always, with Precise on",
                       paragraphs: ["To notice a drive while the app is closed, location has to be Always, with Precise on to measure miles right.",
                                    "iOS asks twice: first \"Allow While Using\", then whether to change it to Always. Choose Always."],
                       without: "With only While Using, drives are missed whenever the app isn't open. Without Precise, miles are rough.",
                       permission: .location),
        OnboardingStep(art: .motion, title: "Motion & Fitness",
                       paragraphs: ["Motion tells driving from walking, so a drive starts when you pull away and ends when you get out.",
                                    "Only the kind of movement is used. It isn't health data and never leaves the phone."],
                       without: "Drives still log, but starts and ends are slower and less exact.",
                       permission: .motion),
        OnboardingStep(art: .notifications, title: "Notifications",
                       paragraphs: ["A note when a drive is logged, with Business and Personal buttons, an evening reminder when drives are waiting, a warning if tracking stops, and a reminder before SideStore's 7-day signature runs out.",
                                    "They're made on this phone. Nothing is sent anywhere."],
                       without: "You won't hear that tracking stopped or that the app is about to expire, so days of drives could go missing.",
                       permission: .notifications),
        OnboardingStep(art: .later, title: "Asked later, only if you use it",
                       paragraphs: ["Calendar, only if you turn on calendar matching. Glovebox reads events and never changes them.",
                                    "Camera and Photos, only when you add a receipt or odometer photo.",
                                    "Clients come from Apple's contact picker, so no contacts permission is needed."]),
        OnboardingStep(art: .healthy, title: "Two habits keep it healthy",
                       paragraphs: ["Refresh in SideStore every 7 days. Glovebox reminds you before it runs out.",
                                    "Back up now and then and keep the file in iCloud Drive. Your drives live only on this phone.",
                                    "You can open this guide again from Settings."]),
    ]
}
