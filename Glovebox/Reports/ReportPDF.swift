import UIKit

/// Draws a MileageReport as a US Letter PDF: title and summary on page 1, the IRS-style log
/// table (date, from, to, purpose, miles, rate, value) that repeats its header on every page,
/// then totals. All numbers come from GloveboxCore; this file only lays them out.
enum ReportPDF {
    private struct Column { let title: String; let width: CGFloat; let right: Bool }

    private static let pageSize = CGSize(width: 612, height: 792)
    private static let margin: CGFloat = 40
    private static let contentWidth: CGFloat = 532
    private static let cellPad: CGFloat = 3
    private static let vPad: CGFloat = 3.5
    private static let headerHeight: CGFloat = 18
    private static let bottomLimit: CGFloat = 792 - 50

    private static let bodyFont = UIFont.systemFont(ofSize: 9)
    private static let boldFont = UIFont.boldSystemFont(ofSize: 9)
    private static let green = UIColor(red: 0.06, green: 0.42, blue: 0.28, alpha: 1)
    private static let grey = UIColor(white: 0.45, alpha: 1)
    private static let stripe = UIColor(white: 0.955, alpha: 1)

    // 532 points wide in total.
    private static func columns(_ scope: ReportScope) -> [Column] {
        if scope == .business {
            return [Column(title: "Date", width: 58, right: false), Column(title: "From", width: 112, right: false),
                    Column(title: "To", width: 112, right: false), Column(title: "Business purpose", width: 96, right: false),
                    Column(title: "Miles", width: 46, right: true), Column(title: "Rate", width: 46, right: true),
                    Column(title: "Value", width: 62, right: true)]
        }
        return [Column(title: "Date", width: 54, right: false), Column(title: "From", width: 100, right: false),
                Column(title: "To", width: 100, right: false), Column(title: "Purpose", width: 80, right: false),
                Column(title: "Type", width: 38, right: false), Column(title: "Miles", width: 44, right: true),
                Column(title: "Rate", width: 46, right: true), Column(title: "Value", width: 70, right: true)]
    }

    private static func cells(_ r: ReportRow, _ scope: ReportScope) -> [String] {
        var purpose = r.purpose.isEmpty ? r.kind.label : r.purpose
        if !r.client.isEmpty { purpose += " (\(r.client))" }
        var c = [ReportFormat.usDate(r.date), r.from.isEmpty ? "Unknown" : r.from,
                 r.to.isEmpty ? "Unknown" : r.to, purpose]
        if scope == .all { c.append(r.kind.label) }
        c.append(ReportFormat.miles(tenths: r.milesTenths))
        c.append(r.kind == .business ? ReportFormat.rate(milli: r.rateMilli) : "")
        c.append(r.kind == .business ? ReportFormat.money(cents: r.valueCents) : "")
        return c
    }

    private static func attr(_ s: String, font: UIFont, right: Bool = false, color: UIColor = .black) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = right ? .right : .left
        p.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }

    private static func textHeight(_ a: NSAttributedString, width: CGFloat, maxLines: Int = 3) -> CGFloat {
        let r = a.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin], context: nil)
        return min(ceil(r.height), ceil(bodyFont.lineHeight * CGFloat(maxLines)))
    }

    private static func draw(_ a: NSAttributedString, in rect: CGRect) {
        a.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    private static func text(_ s: String, at point: CGPoint, width: CGFloat, font: UIFont,
                             right: Bool = false, color: UIColor = .black) {
        let a = attr(s, font: font, right: right, color: color)
        draw(a, in: CGRect(x: point.x, y: point.y, width: width, height: font.lineHeight + 2))
    }

    static func render(_ report: MileageReport) -> Data {
        let cols = columns(report.scope)
        let rowCells = report.rows.map { cells($0, report.scope) }
        let heights: [CGFloat] = rowCells.map { row in
            var h: CGFloat = 0
            for (i, s) in row.enumerated() {
                h = max(h, textHeight(attr(s, font: bodyFont, right: cols[i].right), width: cols[i].width - 2 * cellPad))
            }
            return h + 2 * vPad
        }

        let firstTableTop: CGFloat = 176
        let laterTableTop: CGFloat = 52
        let showMonths = report.months.count > 1 && report.months.count <= 24
        let clientLines = min(report.clients.count, 30)
        let vehicleLines = min(report.vehicles.count, 20)
        let tailHeight: CGFloat = 24 + 10 + (report.leftOutUnsorted > 0 ? 16 : 0)
            + (showMonths ? 20 + 13 * CGFloat(report.months.count) : 0)
            + (clientLines > 0 ? 24 + 13 * CGFloat(clientLines) : 0)
            + (vehicleLines > 0 ? 24 + 13 * CGFloat(vehicleLines) : 0) + 22

        // Which rows go on which page, and where the totals end up.
        var pages: [[Int]] = [[]]
        var y = firstTableTop + headerHeight
        for i in heights.indices {
            if y + heights[i] > bottomLimit {
                pages.append([])
                y = laterTableTop + headerHeight
            }
            pages[pages.count - 1].append(i)
            y += heights[i]
        }
        var tailPage = pages.count - 1
        var tailTop = y
        if !report.rows.isEmpty, y + tailHeight > bottomLimit {
            pages.append([])
            tailPage = pages.count - 1
            tailTop = margin + 20
        }

        let format = UIGraphicsPDFRendererFormat()
        let label = report.range.label()
        format.documentInfo = [
            kCGPDFContextTitle as String: "Mileage report, \(label)",
            kCGPDFContextCreator as String: "Glovebox",
            kCGPDFContextAuthor as String: "Glovebox",
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format)

        return renderer.pdfData { ctx in
            for (pageIndex, rowIdx) in pages.enumerated() {
                ctx.beginPage()
                let g = ctx.cgContext
                let tableTop = pageIndex == 0 ? firstTableTop : laterTableTop

                if pageIndex == 0 {
                    drawTitleBlock(report, label: label, g: g)
                } else {
                    text("Mileage report · \(label)", at: CGPoint(x: margin, y: 28), width: contentWidth, font: .systemFont(ofSize: 8), color: grey)
                }

                if rowIdx.isEmpty, report.rows.isEmpty {
                    text("No drives in this period.", at: CGPoint(x: margin, y: tableTop), width: contentWidth, font: .systemFont(ofSize: 11), color: grey)
                } else if !rowIdx.isEmpty {
                    drawHeader(cols, top: tableTop, g: g)
                    var rowY = tableTop + headerHeight
                    for (n, i) in rowIdx.enumerated() {
                        let h = heights[i]
                        if n % 2 == 1 {
                            g.setFillColor(stripe.cgColor)
                            g.fill(CGRect(x: margin, y: rowY, width: contentWidth, height: h))
                        }
                        var x = margin
                        for (c, s) in rowCells[i].enumerated() {
                            let a = attr(s, font: bodyFont, right: cols[c].right)
                            draw(a, in: CGRect(x: x + cellPad, y: rowY + vPad, width: cols[c].width - 2 * cellPad, height: h - 2 * vPad))
                            x += cols[c].width
                        }
                        rowY += h
                    }
                }

                if pageIndex == tailPage, !report.rows.isEmpty {
                    drawTail(report, cols: cols, top: tailTop, showMonths: showMonths, g: g)
                }

                text("Glovebox", at: CGPoint(x: margin, y: 792 - 34), width: 200, font: .systemFont(ofSize: 8), color: grey)
                text("Page \(pageIndex + 1) of \(pages.count)", at: CGPoint(x: margin, y: 792 - 34), width: contentWidth,
                     font: .systemFont(ofSize: 8), right: true, color: grey)
            }
        }
    }

    private static func drawTitleBlock(_ report: MileageReport, label: String, g: CGContext) {
        text("Mileage report", at: CGPoint(x: margin, y: margin), width: contentWidth, font: .boldSystemFont(ofSize: 22))
        text(label, at: CGPoint(x: margin, y: margin + 32), width: contentWidth, font: .systemFont(ofSize: 13, weight: .semibold), color: green)
        let scope = report.scope == .business ? "Business drives only" : "All drives (business, personal and unsorted)"
        text("\(scope) · made \(ReportFormat.longDate(report.generatedAt)) · rates are the IRS standard mileage rate on each drive's date",
             at: CGPoint(x: margin, y: margin + 54), width: contentWidth, font: .systemFont(ofSize: 8), color: grey)

        let t = report.totals
        var stats: [(String, String)] = [("Drives", ReportFormat.grouped(t.drives)),
                                         ("Business miles", ReportFormat.miles(tenths: t.businessMilesTenths))]
        if report.scope == .all {
            stats.append(("Personal miles", ReportFormat.miles(tenths: t.personalMilesTenths)))
            if t.unsortedMilesTenths > 0 { stats.append(("Unsorted miles", ReportFormat.miles(tenths: t.unsortedMilesTenths))) }
        }
        stats.append(("Business value", ReportFormat.money(cents: t.valueCents)))
        let gap: CGFloat = 8
        let w = (contentWidth - gap * CGFloat(stats.count - 1)) / CGFloat(stats.count)
        for (i, s) in stats.enumerated() {
            let x = margin + CGFloat(i) * (w + gap)
            let box = CGRect(x: x, y: 112, width: w, height: 46)
            g.setFillColor(stripe.cgColor)
            g.addPath(UIBezierPath(roundedRect: box, cornerRadius: 6).cgPath)
            g.fillPath()
            text(s.0.uppercased(), at: CGPoint(x: x + 8, y: 119), width: w - 16, font: .systemFont(ofSize: 7, weight: .semibold), color: grey)
            text(s.1, at: CGPoint(x: x + 8, y: 133), width: w - 16, font: .boldSystemFont(ofSize: 15))
        }
    }

    private static func drawHeader(_ cols: [Column], top: CGFloat, g: CGContext) {
        g.setFillColor(green.cgColor)
        g.fill(CGRect(x: margin, y: top, width: contentWidth, height: headerHeight))
        var x = margin
        for c in cols {
            let a = attr(c.title, font: .systemFont(ofSize: 8, weight: .bold), right: c.right, color: .white)
            draw(a, in: CGRect(x: x + cellPad, y: top + 5, width: c.width - 2 * cellPad, height: 11))
            x += c.width
        }
    }

    private static func drawTail(_ report: MileageReport, cols: [Column], top: CGFloat, showMonths: Bool, g: CGContext) {
        let t = report.totals
        var y = top
        g.setStrokeColor(UIColor.black.cgColor)
        g.setLineWidth(0.8)
        g.move(to: CGPoint(x: margin, y: y)); g.addLine(to: CGPoint(x: margin + contentWidth, y: y)); g.strokePath()
        y += 6

        var totals = [String](repeating: "", count: cols.count)
        totals[0] = "Total · " + (t.drives == 1 ? "1 drive" : "\(ReportFormat.grouped(t.drives)) drives")
        totals[cols.count - 3] = ReportFormat.miles(tenths: t.milesTenths)
        totals[cols.count - 1] = ReportFormat.money(cents: t.valueCents)
        var x = margin
        for (i, s) in totals.enumerated() {
            // The label runs across the first columns; the others stay empty.
            let width = i == 0 ? cols[0].width + cols[1].width + cols[2].width : cols[i].width
            if i == 1 || i == 2 { x += cols[i].width; continue }
            text(s, at: CGPoint(x: x + cellPad, y: y), width: width - 2 * cellPad, font: boldFont, right: cols[i].right)
            x += cols[i].width
        }
        y += 20

        if t.expenseCents > 0 {
            var parts: [String] = []
            if t.parkingCents > 0 { parts.append("Parking \(ReportFormat.money(cents: t.parkingCents))") }
            if t.tollsCents > 0 { parts.append("Tolls \(ReportFormat.money(cents: t.tollsCents))") }
            if t.gasCents > 0 { parts.append("Gas \(ReportFormat.money(cents: t.gasCents))") }
            if t.otherCents > 0 { parts.append("Other \(ReportFormat.money(cents: t.otherCents))") }
            text("Expenses \(ReportFormat.money(cents: t.expenseCents)): " + parts.joined(separator: " · ") + " (not included in mileage value)",
                 at: CGPoint(x: margin, y: y), width: contentWidth, font: .systemFont(ofSize: 8), color: grey)
            y += 12
        }
        if report.leftOutUnsorted > 0 {
            let n = report.leftOutUnsorted
            text("\(n) unsorted drive\(n == 1 ? " is" : "s are") in this period and not counted. Sort \(n == 1 ? "it" : "them") in Glovebox to include \(n == 1 ? "it" : "them").",
                 at: CGPoint(x: margin, y: y), width: contentWidth, font: .systemFont(ofSize: 8, weight: .semibold), color: UIColor(red: 0.7, green: 0.45, blue: 0, alpha: 1))
            y += 16
        }
        if showMonths {
            y += 4
            text("BY MONTH", at: CGPoint(x: margin, y: y), width: 200, font: .systemFont(ofSize: 7, weight: .semibold), color: grey)
            y += 14
            for m in report.months {
                let line = "\(m.month.name): \(m.drives) drive\(m.drives == 1 ? "" : "s"), \(ReportFormat.miles(tenths: m.milesTenths)) mi, \(ReportFormat.money(cents: m.valueCents))"
                text(line, at: CGPoint(x: margin, y: y), width: contentWidth, font: .systemFont(ofSize: 9))
                y += 13
            }
        }
        if !report.clients.isEmpty {
            y += 8
            text("BY CLIENT", at: CGPoint(x: margin, y: y), width: 200, font: .systemFont(ofSize: 7, weight: .semibold), color: grey)
            y += 14
            for c in report.clients.prefix(30) {
                let line = "\(c.name): \(c.drives) drive\(c.drives == 1 ? "" : "s"), \(ReportFormat.miles(tenths: c.milesTenths)) mi, \(ReportFormat.money(cents: c.valueCents))"
                text(line, at: CGPoint(x: margin, y: y), width: contentWidth, font: .systemFont(ofSize: 9))
                y += 13
            }
        }
        if !report.vehicles.isEmpty {
            y += 8
            text("BY VEHICLE", at: CGPoint(x: margin, y: y), width: 200, font: .systemFont(ofSize: 7, weight: .semibold), color: grey)
            y += 14
            for v in report.vehicles.prefix(20) {
                var line = "\(v.name): \(v.drives) drive\(v.drives == 1 ? "" : "s"), \(ReportFormat.miles(tenths: v.milesTenths)) mi"
                if v.businessMilesTenths > 0, v.businessMilesTenths != v.milesTenths {
                    line += " (\(ReportFormat.miles(tenths: v.businessMilesTenths)) business)"
                }
                line += ", \(ReportFormat.money(cents: v.valueCents))"
                if v.expenseCents > 0 { line += ", expenses \(ReportFormat.money(cents: v.expenseCents))" }
                if let o = v.odometer { line += " · odometer \(OdometerEntry.text(o.reading)) on \(ReportFormat.usDate(o.date))" }
                text(line, at: CGPoint(x: margin, y: y), width: contentWidth, font: .systemFont(ofSize: 9))
                y += 13
            }
        }
    }
}
