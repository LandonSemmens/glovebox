import SwiftUI
import SwiftData

extension Drive {
    var taxCheckDrive: TaxCheckDrive {
        let plain = purpose == nil || (purpose?.isBuiltIn == true && purpose?.name == "Business")
        let detail = client != nil || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return TaxCheckDrive(start: startDate, kind: classificationRaw, plainPurpose: plain, hasDetail: detail,
                             hasDestination: !endName.trimmingCharacters(in: .whitespaces).isEmpty,
                             vehicle: vehicle?.name ?? "")
    }
}

/// Top of Reports: what to fix before filing, each row opening the drives (or vehicles) to fix.
struct TaxCheckSection: View {
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }) private var drives: [Drive]
    @Query private var readings: [OdometerReading]

    var body: some View {
        let year = TaxCheck.year(for: .now)
        let check = TaxCheck.build(year: year, drives: drives.map(\.taxCheckDrive),
                                   readings: readings.compactMap { r in
                                       r.vehicle.map { TaxCheckReading(vehicle: $0.name, date: r.date) }
                                   },
                                   now: .now)
        Section {
            ForEach(check.items) { item in
                if item.ok {
                    TaxCheckRow(item: item, year: year)
                } else if item.vehicles.isEmpty {
                    NavigationLink {
                        TaxCheckDrivesView(kind: item.kind, year: year)
                    } label: { TaxCheckRow(item: item, year: year) }
                } else {
                    NavigationLink { VehiclesListView() } label: { TaxCheckRow(item: item, year: year) }
                }
            }
        } header: {
            Text(check.problems == 0 ? "\(String(year)) is ready to file" : "\(String(year)) tax-time check")
        } footer: {
            Text("The IRS asks for each business drive's date, miles, destination and purpose, and each vehicle's total miles for the year, which comes from odometer readings near January 1.")
        }
        .listRowBackground(GB.card)
    }
}

private struct TaxCheckRow: View {
    let item: TaxCheck.Item
    let year: Int

    private var title: String {
        let n = item.count
        let s = n == 1 ? "" : "s"
        let cars = item.vehicles.joined(separator: ", ")
        switch item.kind {
        case .unsorted: return item.ok ? "Every drive is sorted" : "\(n) drive\(s) still to sort"
        case .purpose: return item.ok ? "Every business drive says why" : "\(n) business drive\(s) say only \u{201C}Business\u{201D}"
        case .destination: return item.ok ? "Every business drive has a destination" : "\(n) business drive\(s) without a destination"
        case .startOdometer: return item.ok ? "January 1 odometer recorded" : "No January 1 odometer for \(cars)"
        case .endOdometer: return item.ok ? "December 31 odometer recorded" : "No December 31 odometer for \(cars)"
        }
    }

    private var detail: String? {
        guard !item.ok else { return nil }
        switch item.kind {
        case .unsorted: return "Unsorted drives are left out of reports."
        case .purpose: return "Add a purpose, a client or a note so each one says why you went."
        case .destination: return "Open each one and name where it ended."
        case .startOdometer, .endOdometer: return "Add a reading in Vehicles. A photo of the dash is enough."
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(item.ok ? GB.greenInk : GB.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(GBType.text(.subheadline, item.ok ? .regular : .semibold))
                    .foregroundStyle(item.ok ? GB.fog : GB.paper)
                if let detail {
                    Text(detail).font(GBType.text(.caption)).foregroundStyle(GB.mute)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The drives behind one tax-check row; open one to fix it and it drops off the list.
struct TaxCheckDrivesView: View {
    let kind: TaxCheck.Kind
    let year: Int
    @Query(filter: #Predicate<Drive> { $0.deletedAt == nil }, sort: \Drive.startDate, order: .reverse)
    private var drives: [Drive]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: [Drive] { drives.filter { TaxCheck.matches($0.taxCheckDrive, kind, year: year) } }

    private var title: String {
        switch kind {
        case .unsorted: return "Still to sort"
        case .purpose: return "Needs a purpose"
        case .destination: return "Needs a destination"
        case .startOdometer, .endOdometer: return "Odometer"
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: GBMetric.rowSpacing) {
                if shown.isEmpty {
                    ContentUnavailableView("All fixed", systemImage: "checkmark.circle",
                                           description: Text("Nothing left here for \(String(year))."))
                        .padding(.top, 60)
                }
                ForEach(shown) { d in
                    DriveCard(drive: d)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
            .padding(.horizontal, GBMetric.gutter)
            .padding(.bottom, 32)
            .animation(GBMotion.pick(GBMotion.move, reduce: reduceMotion), value: shown.map(\.persistentModelID))
        }
        .asphalt()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: PersistentIdentifier.self) { id in DriveDetailView(id: id) }
    }
}
