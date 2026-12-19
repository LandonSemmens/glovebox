import SwiftUI

/// The "recording" dot: breathes while a drive is live. Holds still with Reduce Motion.
struct PulseDot: View {
    var color: Color = GB.greenInk
    var size: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .background {
                if !reduceMotion {
                    Circle()
                        .fill(color.opacity(0.35))
                        .phaseAnimator([false, true]) { view, on in
                            view.scaleEffect(on ? 2.4 : 1).opacity(on ? 0 : 1)
                        } animation: { on in
                            on ? .easeOut(duration: 1.3) : .linear(duration: 0.01)
                        }
                }
            }
            .accessibilityHidden(true)
    }
}
