import SwiftUI

/// Paper button: the one main action on a surface.
struct PrimaryButtonStyle: ButtonStyle {
    var fill: Color = GB.paper
    var ink: Color = GB.asphalt
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GBType.text(.body, .bold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .foregroundStyle(ink)
            .background(fill.opacity(enabled ? 1 : 0.35), in: RoundedRectangle(cornerRadius: GBMetric.controlRadius))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(GBMotion.tap, value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: GBMetric.controlRadius))
    }
}

/// Quiet button on a card.
struct SecondaryButtonStyle: ButtonStyle {
    var ink: Color = GB.paper
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GBType.text(.body, .semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .foregroundStyle(ink)
            .background(GB.raised, in: RoundedRectangle(cornerRadius: GBMetric.controlRadius))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(GBMotion.tap, value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: GBMetric.controlRadius))
    }
}

/// 44 pt square icon button on a card.
struct IconButtonStyle: ButtonStyle {
    var ink: Color = GB.paper
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .semibold))
            .frame(width: 50, height: 50)
            .foregroundStyle(ink)
            .background(GB.raised, in: RoundedRectangle(cornerRadius: GBMetric.controlRadius))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(GBMotion.tap, value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: GBMetric.controlRadius))
    }
}

/// Lets a whole card act as a button while it shrinks a touch under the finger.
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .brightness(configuration.isPressed ? 0.03 : 0)
            .animation(GBMotion.tap, value: configuration.isPressed)
    }
}
