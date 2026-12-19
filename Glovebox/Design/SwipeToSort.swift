import SwiftUI

/// Swipe a drive card right for Business, left for Personal. The card slides over a solid
/// panel in that color; past the line it locks (with a tick of haptics) and on release it is
/// stamped. `fliesOff` sends the card off screen (To sort), otherwise it settles back (All drives).
struct SwipeToSort<Content: View>: View {
    var enabled = true
    var fliesOff = true
    let onBusiness: () -> Void
    let onPersonal: () -> Void
    @ViewBuilder var content: Content

    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 360
    @State private var armed = 0          // 1 business, -1 personal
    @State private var stamped = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var threshold: CGFloat { min(130, width * 0.32) }

    var body: some View {
        content
            .offset(x: offset)
            .background { panels }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(HorizontalPan(onChange: drag, onEnd: release))
            .sensoryFeedback(.selection, trigger: armed) { _, new in new != 0 }
            .sensoryFeedback(.success, trigger: stamped)
    }

    @ViewBuilder private var panels: some View {
        let progress = min(1, abs(offset) / threshold)
        ZStack {
            if offset > 0 {
                Panel(kind: .business, progress: progress, armed: armed == 1)
            } else if offset < 0 {
                Panel(kind: .personal, progress: progress, armed: armed == -1)
            }
        }
    }

    private func drag(_ t: CGFloat) {
        guard enabled else { return }
        // Rubber band past the line so it feels anchored.
        let limit = threshold * 1.4
        let x = abs(t) <= limit ? t : (t > 0 ? 1 : -1) * (limit + (abs(t) - limit) * 0.25)
        offset = x
        let newArmed = x >= threshold ? 1 : (x <= -threshold ? -1 : 0)
        if newArmed != armed { armed = newArmed }
    }

    private func release(_ t: CGFloat, _ v: CGFloat) {
        guard enabled else { return }
        let flung = abs(v) > 900 && abs(t) > 40
        let side = armed != 0 ? armed : (flung ? (t > 0 ? 1 : -1) : 0)
        armed = 0
        guard side != 0 else {
            withAnimation(GBMotion.pick(GBMotion.tap, reduce: reduceMotion)) { offset = 0 }
            return
        }
        stamped += 1
        let act = side == 1 ? onBusiness : onPersonal
        if fliesOff {
            withAnimation(GBMotion.pick(.spring(response: 0.3, dampingFraction: 0.9), reduce: reduceMotion)) {
                offset = CGFloat(side) * (width + 60)
            } completion: {
                act()
            }
        } else {
            act()
            withAnimation(GBMotion.pick(GBMotion.move, reduce: reduceMotion)) { offset = 0 }
        }
    }

    /// What shows under the card as it slides.
    private struct Panel: View {
        let kind: Classification
        let progress: CGFloat
        let armed: Bool

        var body: some View {
            let business = kind == .business
            RoundedRectangle(cornerRadius: GBMetric.cardRadius)
                .fill(business ? GB.green : GB.yellow)
                .overlay(alignment: business ? .leading : .trailing) {
                    VStack(spacing: 6) {
                        Image(systemName: kind.symbol)
                            .font(.system(size: 22, weight: .semibold))
                            .scaleEffect(armed ? 1.15 : 0.85 + 0.15 * progress)
                        Text(kind.label).gbLabel(11, color: business ? GB.paper : GB.asphalt)
                    }
                    .foregroundStyle(business ? GB.paper : GB.asphalt)
                    .frame(width: 104)
                    .opacity(0.35 + 0.65 * progress)
                    .animation(GBMotion.tap, value: armed)
                }
                .accessibilityHidden(true)
        }
    }
}
