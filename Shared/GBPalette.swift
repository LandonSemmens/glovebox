import SwiftUI

extension Color {
    /// 0xRRGGBB, opaque.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// The Mile Marker palette: the road at night. Green is business, lane-line yellow is personal.
/// Shared by the app and the widget extension so both draw the same colors.
enum GB {
    /// Deepest ground: behind sheets, map casing.
    static let night = Color(hex: 0x101214)
    /// Screen background.
    static let asphalt = Color(hex: 0x17191C)
    /// Map land in drawn previews.
    static let mapLand = Color(hex: 0x1C2124)
    /// Cards and grouped rows.
    static let card = Color(hex: 0x24282D)
    /// Secondary buttons and controls sitting on a card.
    static let raised = Color(hex: 0x2F343A)
    /// Hairlines, empty tracks.
    static let line = Color(hex: 0x33383E)

    /// Business fill (buttons, swipe panel, toggles).
    static let green = Color(hex: 0x0F6B47)
    /// Business on dark: money, strokes, live dot.
    static let greenInk = Color(hex: 0x3FD08A)
    /// Personal, and anything waiting to be sorted.
    static let yellow = Color(hex: 0xF2C230)
    /// Primary text and the primary button.
    static let paper = Color(hex: 0xF3F5F1)
    /// Secondary text.
    static let fog = Color(hex: 0xC9CED2)
    /// Labels and captions.
    static let mute = Color(hex: 0x9BA3A9)
    /// Axis ticks and tertiary text.
    static let dim = Color(hex: 0x7E868C)
    /// Destructive.
    static let coral = Color(hex: 0xFF8A7A)

    /// Business / personal / unsorted by their stored raw value.
    static func kind(_ raw: String) -> Color {
        switch raw {
        case "business": return greenInk
        case "personal": return yellow
        default: return mute
        }
    }
}
