import SwiftUI
import SwiftData

/// Opens a drive by its database id (the drive lists push these).
struct DriveDetailView: View {
    let id: PersistentIdentifier
    @Environment(\.modelContext) private var ctx

    var body: some View {
        if let drive = ctx.model(for: id) as? Drive {
            DriveDetailContent(drive: drive)
        } else {
            ContentUnavailableView("Drive not found", systemImage: "car",
                                   description: Text("It may have been deleted."))
                .asphalt()
        }
    }
}

/// Everything about one drive, top to bottom: the route, the numbers, Business or Personal,
/// the timeline with stops, speeds, purpose, client, vehicle, expenses, notes and fixes.
struct DriveDetailContent: View {
    @Bindable var drive: Drive
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Purpose.sortOrder) private var purposes: [Purpose]
    @Query(sort: \Vehicle.name) private var vehicles: [Vehicle]

    @State private var showMap = false
    @State private var showEdit = false
    @State private var showSplit = false
    @State private var showMove = false
    @State private var askJoin = false
    @State private var askTrash = false
    @State private var nextDrive: Drive?
    @Namespace private var zoom

    private var points: [GeoPoint] { DriveEdits.track(drive) }
    private var hasRoute: Bool { (drive.route?.coordinates.count ?? 0) >= 4 }

    var body: some View {
        let pts = points
        let stops = hasRoute ? StopFinder.stops(pts) : []
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if hasRoute {
                    Button { showMap = true } label: {
                        DriveRouteMap(points: pts, stops: stops)
                            .frame(height: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                            .overlay(alignment: .topTrailing) {
                                Label("Open map", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .labelStyle(.iconOnly)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(GB.paper)
                                    .frame(width: 36, height: 36)
                                    .background(GB.night.opacity(0.8), in: Circle())
                                    .padding(10)
                            }
                    }
                    .buttonStyle(PressableCardStyle())
                    .matchedTransitionSource(id: "map", in: zoom)
                    .accessibilityLabel("Route map. Opens full screen")
                } else {
                    NoRouteCard(manual: drive.isManual)
                }

                DetailHeadline(drive: drive)
                DetailFigures(drive: drive, points: pts)
                KindPicker(drive: drive)
                if drive.hasSuggestion {
                    SuggestionStrip(drive: drive)
                } else if drive.autoSorted, !drive.suggestionReason.isEmpty {
                    Label("Sorted automatically: \(drive.suggestionReason)", systemImage: "sparkles")
                        .font(GBType.text(.footnote))
                        .foregroundStyle(GB.mute)
                }

                DetailCard(title: "Timeline") {
                    DetailTimeline(drive: drive, stops: stops)
                }

                DetailCard(title: "Details") {
                    DetailPickerRow(title: "Purpose", value: drive.purpose?.name ?? "None") {
                        Button("None") { setPurpose(nil) }
                        ForEach(purposes.filter { drive.classification == .unsorted || $0.classification == drive.classification }) { p in
                            Button(p.name) { setPurpose(p) }
                        }
                    }
                    FactDivider()
                    DetailPickerRow(title: "Vehicle", value: drive.vehicle?.name ?? "None") {
                        ForEach(vehicles) { v in Button(v.name) { setVehicle(v) } }
                    }
                    FactDivider()
                    FactRow(title: "Client", value: drive.client?.name ?? "None")
                    FactDivider()
                    FactRow(title: "Round trip", value: drive.roundTrip ? "Yes, return leg included" : "No")
                    FactDivider()
                    FactRow(title: "Recorded", value: drive.isManual ? "Added by hand" : (hasRoute ? "Automatically, \(pts.count) GPS points" : "Automatically"))
                }

                DetailExpenses(drive: drive)

                DetailCard(title: "Notes") {
                    TextField("Add a note: who you met, what for", text: $drive.notes, axis: .vertical)
                        .font(GBType.text(.body))
                        .foregroundStyle(GB.paper)
                        .lineLimit(2...8)
                        .padding(.vertical, 6)
                }

                DetailCard(title: "Fix this drive") {
                    ActionRow(title: "Split at a stop", symbol: "scissors", enabled: DriveEdits.canSplit(drive)) { showSplit = true }
                    FactDivider()
                    ActionRow(title: "Move start or end on the map", symbol: "mappin.and.ellipse", enabled: DriveEdits.canMove(drive)) { showMove = true }
                    if let next = nextDrive {
                        FactDivider()
                        ActionRow(title: "Join with next drive (\(Fmt.miles(next.miles)) mi)", symbol: "link") { askJoin = true }
                    }
                    FactDivider()
                    ActionRow(title: "Move to Trash", symbol: "trash", tint: GB.coral) { askTrash = true }
                }
                if !DriveEdits.canSplit(drive) {
                    Text(drive.roundTrip ? "Turn off Round trip to split this drive." : "Splitting and moving points need a recorded route.")
                        .font(GBType.text(.caption))
                        .foregroundStyle(GB.dim)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, GBMetric.gutter)
            .padding(.bottom, 40)
        }
        .asphalt()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(drive.startDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showEdit = true }
            }
        }
        .onAppear { nextDrive = DriveEdits.next(after: drive, ctx) }
        .onDisappear { try? ctx.save() }
        .fullScreenCover(isPresented: $showMap) {
            RouteMapScreen(drive: drive, points: pts, stops: stops)
                .navigationTransition(.zoom(sourceID: "map", in: zoom))
        }
        .sheet(isPresented: $showEdit) { NavigationStack { DriveEditorView(drive: drive) } }
        .sheet(isPresented: $showSplit) { NavigationStack { SplitDriveView(drive: drive) { showSplit = false } } }
        .sheet(isPresented: $showMove) { NavigationStack { MoveEndpointView(drive: drive) { showMove = false } } }
        .confirmationDialog("Join with the next drive?", isPresented: $askJoin, titleVisibility: .visible) {
            Button("Join") {
                if let next = nextDrive { DriveEdits.join([drive, next], ctx) }
                nextDrive = DriveEdits.next(after: drive, ctx)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They become one drive with their miles added up. You can undo this.")
        }
        .confirmationDialog("Move this drive to Trash?", isPresented: $askTrash, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) {
                EditHistory.shared.perform("Moved to Trash", [drive]) { Store.trash(drive, in: ctx) }
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Trash keeps it for 30 days. You can undo this.")
        }
    }

    private func setPurpose(_ p: Purpose?) {
        EditHistory.shared.perform("Changed purpose", [drive]) {
            drive.purpose = p
            if let p, drive.classification != p.classification {
                drive.clearSuggestion()
                drive.classification = p.classification
            }
            try? ctx.save()
            WidgetSync.refresh(ctx)
        }
    }

    private func setVehicle(_ v: Vehicle) {
        drive.vehicle = v
        try? ctx.save()
    }
}
