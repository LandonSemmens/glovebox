import SwiftUI
import UIKit

// Older names used across the app, now pointing at the Mile Marker palette (Shared/GBPalette.swift).
extension Color {
    static let asphalt = GB.asphalt
    static let card = GB.card
    static let business = GB.green
    static let businessBright = GB.greenInk
    static let personal = GB.yellow
    static let unsortedGrey = GB.mute
    static let paper = GB.paper
}

extension Classification {
    var color: Color {
        switch self {
        case .business: return GB.greenInk
        case .personal: return GB.yellow
        case .unsorted: return GB.mute
        }
    }
    /// Shape cue so color is never the only difference.
    var symbol: String {
        switch self {
        case .business: return "briefcase.fill"
        case .personal: return "house.fill"
        case .unsorted: return "circle.dashed"
        }
    }
}

extension Font {
    /// Overpass at a size, scaling with Dynamic Type.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        switch weight {
        case .regular, .light, .thin, .ultraLight, .medium, .semibold: return GBType.display(size, .semibold)
        case .heavy: return GBType.display(size, .extraBold)
        case .black: return GBType.display(size, .black)
        default: return GBType.display(size, .bold)
        }
    }
}

/// Spacing and corner radii, so every screen keeps the same rhythm.
enum GBMetric {
    static let gutter: CGFloat = 16
    static let cardRadius: CGFloat = 20
    static let controlRadius: CGFloat = 14
    static let rowSpacing: CGFloat = 12
}

/// Motion timings. Feedback is fast, arrivals settle, the route draws with an exponential ease-out.
/// With Reduce Motion on, movement turns into a short fade (`GBMotion.pick`).
enum GBMotion {
    static let tap = Animation.spring(response: 0.26, dampingFraction: 0.82)
    static let move = Animation.spring(response: 0.42, dampingFraction: 0.88)
    static let arrive = Animation.spring(response: 0.6, dampingFraction: 0.86)
    static let draw = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.9)
    static let fade = Animation.easeOut(duration: 0.2)

    static func pick(_ animation: Animation, reduce: Bool) -> Animation { reduce ? fade : animation }
}

/// Screen ground and the reading face for everything below it.
struct AsphaltBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(GB.asphalt)
            .font(GBType.text(.body))
    }
}

extension View {
    func asphalt() -> some View { modifier(AsphaltBackground()) }
    /// Grouped-list row on the card color.
    func gbRow() -> some View { listRowBackground(GB.card) }
}

/// UIKit bars and controls that SwiftUI styles through appearance proxies.
@MainActor
enum GBAppearance {
    static func apply() {
        let large = UIFont(name: "Overpass-Black", size: 34) ?? .systemFont(ofSize: 34, weight: .black)
        let inline = UIFont(name: "Overpass-ExtraBold", size: 17) ?? .systemFont(ofSize: 17, weight: .bold)
        let paper = UIColor(GB.paper)
        let nav = UINavigationBar.appearance()
        nav.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large),
                                        .foregroundColor: paper]
        nav.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: inline),
                                   .foregroundColor: paper]

        let seg = UISegmentedControl.appearance()
        let segFont = UIFont(name: "PublicSans-SemiBold", size: 14) ?? .systemFont(ofSize: 14, weight: .semibold)
        seg.selectedSegmentTintColor = paper
        seg.setTitleTextAttributes([.font: UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: segFont),
                                    .foregroundColor: UIColor(GB.fog)], for: .normal)
        seg.setTitleTextAttributes([.font: UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: segFont),
                                    .foregroundColor: UIColor(GB.asphalt)], for: .selected)

        let item = UITabBarItem.appearance()
        item.badgeColor = UIColor(GB.yellow)
        item.setBadgeTextAttributes([.foregroundColor: UIColor(GB.asphalt)], for: .normal)
    }
}
