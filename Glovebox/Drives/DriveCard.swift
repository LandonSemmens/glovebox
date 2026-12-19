import SwiftUI
import SwiftData

/// One drive: its real route on a map, the day, miles and money, where it started and ended.
/// The map and text are the tappable part; a suggestion strip sits below them in the same card.
struct DriveCard: View {
    let drive: Drive
    var showsKind = true
    var selected: Bool? = nil
    var zoom: Namespace.ID? = nil
    /// When set (select mode, Trash), tapping calls this instead of opening the drive.
    var onTap: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let onTap {
                Button(action: onTap) { DriveCardFace(drive: drive, showsKind: showsKind, selected: selected) }
                    .buttonStyle(PressableCardStyle())
            } else {
                NavigationLink(value: drive.persistentModelID) {
                    DriveCardFace(drive: drive, showsKind: showsKind, selected: selected)
                }
                .buttonStyle(PressableCardStyle())
            }
            if drive.hasSuggestion && selected == nil {
                SuggestionStrip(drive: drive)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .background(GB.card)
        .clipShape(RoundedRectangle(cornerRadius: GBMetric.cardRadius))
        .overlay {
            if selected == true {
                RoundedRectangle(cornerRadius: GBMetric.cardRadius).strokeBorder(GB.greenInk, lineWidth: 2)
            }
        }
        .modifier(ZoomSource(id: drive.persistentModelID, namespace: zoom))
    }
}

/// Map plus text: the part of a drive card that opens the drive.
struct DriveCardFace: View {
    let drive: Drive
    var showsKind = true
    var selected: Bool? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let c = drive.route?.coordinates, c.count >= 4 {
                RouteMapView(coordinates: c, height: 118, cornerRadius: 0,
                             label: "Map of the route from \(drive.startName.isEmpty ? "the start" : drive.startName) to \(drive.endName.isEmpty ? "the end" : drive.endName)")
            }
            DriveCardText(drive: drive, showsKind: showsKind, selected: selected)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, drive.hasSuggestion && selected == nil ? 8 : 14)
        }
        .contentShape(Rectangle())
    }
}

/// The text block of a drive card.
struct DriveCardText: View {
    let drive: Drive
    var showsKind = true
    var selected: Bool? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    private var potential: Double { drive.miles * MileageRates.rate(on: drive.startDate) }

    private var meta: String {
        var parts: [String] = []
        if let p = drive.purpose, p.name != drive.classification.label { parts.append(p.name) }
        if let c = drive.client { parts.append(c.name) }
        if drive.roundTrip { parts.append("Round trip") }
        let spent = drive.expenseTotals.totalCents
        if spent > 0 { parts.append("Expenses \(ReportFormat.money(cents: spent))") }
        if drive.autoSorted, !drive.suggestionReason.isEmpty { parts.append("Auto: \(drive.suggestionReason)") }
        if !drive.notes.isEmpty { parts.append(drive.notes) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            StopsTimeline(start: drive.startName, startTime: drive.startDate,
                          end: drive.roundTrip ? RoundTrip.label(drive.endName) : drive.endName, endTime: drive.endDate)
            if !meta.isEmpty {
                Text(meta)
                    .font(GBType.text(.caption))
                    .foregroundStyle(GB.mute)
                    .lineLimit(typeSize.isAccessibilitySize ? 6 : 2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        layout {
            if let selected {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(selected ? GB.greenInk : GB.mute)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityLabel(selected ? "Selected" : "Not selected")
            }
            Text(drive.startDate, format: .dateTime.weekday(.abbreviated).day()).gbLabel()
            Text("\(Fmt.miles(drive.miles)) mi")
                .font(GBType.figure(18))
                .foregroundStyle(GB.paper)
            switch drive.classification {
            case .business:
                Text(Fmt.money(drive.value)).font(GBType.figure(14, bold: false)).foregroundStyle(GB.greenInk)
            case .unsorted:
                Text(Fmt.money(potential)).font(GBType.figure(14, bold: false)).foregroundStyle(GB.dim)
                    .accessibilityLabel("\(Fmt.money(potential)) if business")
            case .personal:
                EmptyView()
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if showsKind && drive.classification != .unsorted {
                KindTag(kind: drive.classification)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(GBMotion.tap, value: drive.classificationRaw)
    }
}

/// Marks a view as the place the drive's detail screen zooms out of.
struct ZoomSource: ViewModifier {
    let id: PersistentIdentifier
    let namespace: Namespace.ID?
    func body(content: Content) -> some View {
        if let namespace {
            content.matchedTransitionSource(id: id, in: namespace) { src in
                src.clipShape(RoundedRectangle(cornerRadius: GBMetric.cardRadius))
            }
        } else {
            content
        }
    }
}
