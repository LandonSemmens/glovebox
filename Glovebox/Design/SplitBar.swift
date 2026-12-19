import SwiftUI

/// Business and personal miles laid end to end on one track, like lane paint on the road.
/// The track's length is `scaleMax` miles; ticks under it count up in round steps.
struct SplitBar: View {
    let business: Double
    let personal: Double
    let unsorted: Double
    var showsScale = true
    var height: CGFloat = 8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var total: Double { business + personal + unsorted }
    private var scaleMax: Double { MileScale.niceMax(total) }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                let unit = scaleMax > 0 ? w / scaleMax : 0
                HStack(spacing: 2) {
                    if business > 0 { segment(GB.green, business * unit) }
                    if personal > 0 { segment(GB.yellow, personal * unit) }
                    if unsorted > 0 { segment(GB.mute.opacity(0.55), unsorted * unit) }
                    Spacer(minLength: 0)
                }
                .frame(width: w, alignment: .leading)
                .scaleEffect(x: shown ? 1 : 0.001, anchor: .leading)
                .background(GB.card, in: Capsule())
                .clipShape(Capsule())
            }
            .frame(height: height)
            if showsScale {
                HStack {
                    ForEach(MileScale.ticks(scaleMax), id: \.self) { t in
                        Text(MileScale.label(t))
                        if t != scaleMax { Spacer(minLength: 0) }
                    }
                }
                .font(GBType.figure(10, bold: false))
                .foregroundStyle(GB.dim)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Miles by type")
        .accessibilityValue("Business \(Fmt.miles(business)), personal \(Fmt.miles(personal)), to sort \(Fmt.miles(unsorted))")
        .onAppear {
            withAnimation(GBMotion.pick(GBMotion.arrive.delay(0.05), reduce: reduceMotion)) { shown = true }
        }
        .animation(GBMotion.pick(GBMotion.move, reduce: reduceMotion), value: total)
    }

    private func segment(_ color: Color, _ width: CGFloat) -> some View {
        Rectangle().fill(color).frame(width: max(0, width))
    }
}

/// Round numbers for the mile scale under the bar: 0, 100, 200 ... with five steps.
enum MileScale {
    static func niceMax(_ total: Double) -> Double {
        guard total > 0 else { return 100 }
        let steps: [Double] = [10, 25, 50, 100, 150, 200, 250, 300, 400, 500, 750, 1000, 1500, 2000, 2500,
                               3000, 4000, 5000, 7500, 10000, 15000, 20000, 25000, 30000, 40000, 50000]
        return steps.first { $0 >= total * 1.08 } ?? (ceil(total * 1.1 / 10000) * 10000)
    }

    static func ticks(_ max: Double) -> [Double] { (0...5).map { max * Double($0) / 5 } }

    static func label(_ v: Double) -> String {
        v >= 10000 ? "\(Int(v / 1000))k" : String(Int(v))
    }
}
