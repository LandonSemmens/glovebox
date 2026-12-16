import Foundation
import SwiftData

extension Drive {
    /// The slice of a drive that reports and summaries use (pure logic lives in GloveboxCore).
    var logDrive: LogDrive {
        let e = expenseTotals.dollars
        return LogDrive(startDate: startDate, endDate: endDate, startName: startName, endName: endName,
                        miles: miles, kind: LogKind(raw: classificationRaw), purpose: purpose?.name ?? "",
                        client: client?.name ?? "", vehicle: vehicle?.name ?? "", notes: notes,
                        parking: e.parking, tolls: e.tolls, gas: e.gas, otherExpenses: e.other, roundTrip: roundTrip)
    }
}

enum ReportData {
    /// Drives that start inside `range`, trash left out.
    static func drives(in range: ReportRange, _ ctx: ModelContext) -> [LogDrive] {
        let start = range.start, end = range.end
        let fd = FetchDescriptor<Drive>(predicate: #Predicate<Drive> {
            $0.deletedAt == nil && $0.startDate >= start && $0.startDate < end
        })
        return ((try? ctx.fetch(fd)) ?? []).map(\.logDrive)
    }

    static func build(_ range: ReportRange, scope: ReportScope, _ ctx: ModelContext) -> MileageReport {
        MileageReport.build(drives: drives(in: range, ctx), range: range, scope: scope, odometers: odometers(ctx))
    }

    static func odometers(_ ctx: ModelContext) -> [OdometerEntry] {
        ((try? ctx.fetch(FetchDescriptor<OdometerReading>())) ?? []).compactMap { r in
            guard let v = r.vehicle else { return nil }
            return OdometerEntry(vehicle: v.name, date: r.date, reading: r.reading)
        }
    }
}

/// A finished report: the numbers plus the PDF and CSV files, ready to share or save.
struct ReportFiles: Identifiable, Hashable {
    let id = UUID()
    let report: MileageReport
    let baseName: String
    let pdf: Data
    let csv: Data
    let pdfURL: URL
    let csvURL: URL

    static func == (a: ReportFiles, b: ReportFiles) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// Renders both files and writes copies to the temporary folder (the share sheet needs real files).
    static func make(_ report: MileageReport) throws -> ReportFiles {
        let base = ReportNaming.baseName(for: report.range, scope: report.scope)
        let pdf = ReportPDF.render(report)
        let csv = ReportCSV.data(report)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Glovebox Reports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let pdfURL = dir.appendingPathComponent(base + ".pdf")
        let csvURL = dir.appendingPathComponent(base + ".csv")
        try pdf.write(to: pdfURL, options: .atomic)
        try csv.write(to: csvURL, options: .atomic)
        return ReportFiles(report: report, baseName: base, pdf: pdf, csv: csv, pdfURL: pdfURL, csvURL: csvURL)
    }
}
