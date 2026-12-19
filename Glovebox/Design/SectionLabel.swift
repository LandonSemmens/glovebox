import SwiftUI

/// "TO SORT · 3" on the left, an optional hint on the right.
struct SectionLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).gbLabel()
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(GBType.text(.caption))
                    .foregroundStyle(GB.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}
