import SwiftUI

/// Business / Personal / To sort, as a small solid tag with an icon (never color alone).
struct KindTag: View {
    let kind: Classification
    var compact = false

    private var fill: Color {
        switch kind {
        case .business: return GB.green
        case .personal: return GB.yellow
        case .unsorted: return GB.raised
        }
    }

    private var ink: Color {
        switch kind {
        case .business: return GB.paper
        case .personal: return GB.asphalt
        case .unsorted: return GB.fog
        }
    }

    private var title: String { kind == .unsorted ? "To sort" : kind.label }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: kind.symbol).imageScale(.small)
            if !compact { Text(title) }
        }
        .font(GBType.text(.caption, .bold))
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, 3)
        .foregroundStyle(ink)
        .background(fill, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}
