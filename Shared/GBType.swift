import SwiftUI

/// Three bundled faces (SIL OFL 1.1, in Resources/Fonts), each with one job:
/// Overpass for headings and big numbers, Overpass Mono for miles and dollars,
/// Public Sans for everything people read. All of them scale with Dynamic Type.
/// If a font file ever fails to load, iOS falls back to the system font at the same size.
enum GBType {
    enum Weight { case regular, medium, semibold, bold }
    enum Display { case semibold, bold, extraBold, black }

    /// Body copy and controls, sized like the matching system text style.
    static func text(_ style: Font.TextStyle, _ weight: Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .regular: name = "PublicSans-Regular"
        case .medium: name = "PublicSans-Medium"
        case .semibold: name = "PublicSans-SemiBold"
        case .bold: name = "PublicSans-Bold"
        }
        return .custom(name, size: size(of: style), relativeTo: style)
    }

    /// Headings and the big numbers.
    static func display(_ size: CGFloat, _ weight: Display = .black) -> Font {
        let name: String
        switch weight {
        case .semibold: name = "Overpass-SemiBold"
        case .bold: name = "Overpass-Bold"
        case .extraBold: name = "Overpass-ExtraBold"
        case .black: name = "Overpass-Black"
        }
        return .custom(name, size: size, relativeTo: style(for: size))
    }

    /// Miles, dollars, times: tabular by design, so columns of figures line up.
    static func figure(_ size: CGFloat, bold: Bool = true) -> Font {
        .custom(bold ? "OverpassMono-Bold" : "OverpassMono-Medium", size: size, relativeTo: style(for: size))
    }

    /// Small tracked caps for section and field labels. Pair with `.tracking(GBType.labelTracking)`.
    static func label(_ size: CGFloat = 12) -> Font {
        .custom("Overpass-ExtraBold", size: size, relativeTo: .caption)
    }

    static let labelTracking: CGFloat = 1.6

    private static func size(of style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline: return 17
        case .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        default: return 17
        }
    }

    private static func style(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case 30...: return .largeTitle
        case 24..<30: return .title
        case 20..<24: return .title3
        case 16.5..<20: return .body
        case 14..<16.5: return .subheadline
        case 12.5..<14: return .footnote
        default: return .caption
        }
    }
}

extension Text {
    /// Tracked uppercase label in the label face.
    func gbLabel(_ size: CGFloat = 12, color: Color = GB.mute) -> some View {
        self.font(GBType.label(size))
            .tracking(GBType.labelTracking)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}
