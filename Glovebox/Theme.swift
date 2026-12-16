import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
    static let asphalt = Color(hex: 0x17191C)
    static let card = Color(hex: 0x24282D)
    static let business = Color(hex: 0x0F6B47)
    static let businessBright = Color(hex: 0x2FAE7C)
    static let personal = Color(hex: 0xF2C230)
    static let unsortedGrey = Color(hex: 0x8A9099)
    static let paper = Color(hex: 0xF3F5F1)
}

extension Classification {
    var color: Color {
        switch self {
        case .business: return .businessBright
        case .personal: return .personal
        case .unsorted: return .unsortedGrey
        }
    }
}

/// Overpass (SIL OFL 1.1, bundled in Resources/Fonts) for numbers and headings. It scales with
/// Dynamic Type; if the font file ever fails to load, iOS falls back to the system font.
extension Font {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        let name: String
        switch weight {
        case .regular, .light, .thin, .ultraLight: name = "Overpass-Regular"
        case .medium, .semibold: name = "Overpass-SemiBold"
        case .heavy, .black: name = "Overpass-ExtraBold"
        default: name = "Overpass-Bold"
        }
        let style: Font.TextStyle = size >= 26 ? .title : size >= 20 ? .title3 : size >= 17 ? .headline : .subheadline
        return .custom(name, size: size, relativeTo: style)
    }
}

struct AsphaltBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color.asphalt)
    }
}
extension View {
    func asphalt() -> some View { modifier(AsphaltBackground()) }
}
