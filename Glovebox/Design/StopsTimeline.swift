import SwiftUI

/// Where a drive started and ended, each with its time: green ring, then lane-yellow dot,
/// joined by a thin line, the same marks the route map uses.
struct StopsTimeline: View {
    let start: String
    let startTime: Date
    let end: String
    let endTime: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Row(name: start.isEmpty ? "Start not named" : start, time: startTime, isStart: true, named: !start.isEmpty)
            Rectangle()
                .fill(GB.line)
                .frame(width: 1.5, height: 8)
                .padding(.leading, 4.25)
                .accessibilityHidden(true)
            Row(name: end.isEmpty ? "End not named" : end, time: endTime, isStart: false, named: !end.isEmpty)
        }
    }

    private struct Row: View {
        let name: String
        let time: Date
        let isStart: Bool
        let named: Bool

        var body: some View {
            HStack(spacing: 10) {
                Group {
                    if isStart {
                        Circle().strokeBorder(GB.greenInk, lineWidth: 2)
                    } else {
                        Circle().fill(GB.yellow)
                    }
                }
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
                Text(name)
                    .font(GBType.text(.subheadline, named ? .medium : .regular))
                    .foregroundStyle(named ? GB.paper : GB.mute)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(time, format: .dateTime.hour().minute())
                    .font(GBType.figure(13, bold: false))
                    .foregroundStyle(GB.mute)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(isStart ? "From" : "To") \(name) at \(time.formatted(date: .omitted, time: .shortened))")
        }
    }
}
