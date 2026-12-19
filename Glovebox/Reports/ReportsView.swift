import SwiftUI
import SwiftData
import PDFKit
import UniformTypeIdentifiers

/// Make a report for any dates, share it or save it to the remembered Files folder,
/// and turn on the monthly auto-save.
struct ReportsView: View {
    @Environment(\.modelContext) private var ctx
    @AppStorage("reportPreset") private var presetRaw = ReportPreset.lastMonth.rawValue
    @AppStorage(ReportAutoSaver.scopeKey) private var scopeRaw = ReportScope.business.rawValue
    @AppStorage(ReportAutoSaver.enabledKey) private var autoOn = false
    @AppStorage(ReportFolder.nameKey) private var folderName = ""
    @State private var customFrom = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var customTo = Date()
    @State private var result: ReportFiles?
    @State private var errorText: String?
    @State private var pickFolder = false
    @State private var autoStatus = ReportAutoSaver.status
    @State private var savedNote: String?

    private var preset: ReportPreset { ReportPreset(rawValue: presetRaw) ?? .lastMonth }
    private var scope: ReportScope { ReportScope(rawValue: scopeRaw) ?? .business }
    private var range: ReportRange { preset.range(now: .now, customFrom: customFrom, customTo: customTo) }

    var body: some View {
        let preview = ReportData.build(range, scope: scope, ctx)
        Form {
            TaxCheckSection()

            Section {
                Picker("Period", selection: $presetRaw) {
                    ForEach(ReportPreset.allCases) { p in Text(p.title).tag(p.rawValue) }
                }
                if preset == .custom {
                    DatePicker("From", selection: $customFrom, displayedComponents: .date)
                    DatePicker("To", selection: $customTo, displayedComponents: .date)
                }
                Picker("Include", selection: $scopeRaw) {
                    ForEach(ReportScope.allCases) { s in Text(s.title).tag(s.rawValue) }
                }
            } header: {
                Text("Report")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(range.label()): \(preview.totals.drives) drives, \(ReportFormat.miles(tenths: preview.totals.milesTenths)) mi, \(ReportFormat.money(cents: preview.totals.valueCents)).")
                    if preview.leftOutUnsorted > 0 {
                        Text("\(preview.leftOutUnsorted) unsorted drives in this period are left out until you sort them.")
                            .foregroundStyle(Color.personal)
                    }
                }
            }
            .listRowBackground(Color.card)

            Section {
                Button { makeReport() } label: {
                    Label("Make report", systemImage: "doc.text")
                        .font(GBType.text(.headline, .semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(GB.green)
                .listRowBackground(Color.clear)
            }

            Section {
                if folderName.isEmpty {
                    Button("Choose a folder in Files") { pickFolder = true }
                } else {
                    HStack {
                        Label(folderName, systemImage: "folder.fill")
                        Spacer()
                    }
                    Button("Change folder") { pickFolder = true }
                    Button("Stop using this folder", role: .destructive) {
                        ReportFolder.forget()
                        folderName = ""
                        autoOn = false
                    }
                }
            } header: {
                Text("Save location")
            } footer: {
                Text("Pick any folder in the Files app, in iCloud Drive or On My iPhone. Glovebox remembers it and saves a PDF and a CSV there.")
            }
            .listRowBackground(Color.card)

            Section {
                Toggle("Save last month's report on the 1st", isOn: $autoOn)
                    .disabled(folderName.isEmpty)
                    .onChange(of: autoOn) { _, on in
                        if on {
                            ReportAutoSaver.runIfDue(ctx)
                            ReportAutoSaver.scheduleNext()
                        }
                        autoStatus = ReportAutoSaver.status
                    }
                if autoOn, !folderName.isEmpty {
                    Button("Save last month now") { saveLastMonthNow() }
                }
                if let n = savedNote { Text(n).font(GBType.text(.footnote)).foregroundStyle(GB.mute) }
                if !autoStatus.isEmpty { Text(autoStatus).font(GBType.text(.footnote)).foregroundStyle(GB.mute) }
            } header: {
                Text("Monthly auto-save")
            } footer: {
                Text(folderName.isEmpty ? "Choose a folder first."
                     : "Uses the same \"Include\" choice as above. iOS may run this in the background early on the 1st; if it doesn't, the report is saved the next time you open Glovebox. A month is never saved twice.")
            }
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("Reports")
        .navigationDestination(item: $result) { files in ReportResultView(files: files) }
        .folderPicker(isPresented: $pickFolder) { err in
            if let err { errorText = err } else { folderName = ReportFolder.displayName }
        }
        .alert("Something went wrong", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorText ?? "") }
    }

    private func makeReport() {
        do { result = try ReportFiles.make(ReportData.build(range, scope: scope, ctx)) }
        catch { errorText = error.localizedDescription }
    }

    private func saveLastMonthNow() {
        let month = MonthKey(containing: .now).adding(-1)
        do {
            try ReportAutoSaver.save(month, ctx)
            savedNote = "Saved \(month.name) to \(folderName)."
        } catch {
            savedNote = nil
            errorText = error.localizedDescription
        }
    }
}

/// The finished report: a preview, plus Save to folder and Share.
struct ReportResultView: View {
    let files: ReportFiles
    @AppStorage(ReportFolder.nameKey) private var folderName = ""
    @State private var message: String?
    @State private var pickFolder = false

    var body: some View {
        VStack(spacing: 0) {
            PDFPreview(data: files.pdf)
            VStack(spacing: 10) {
                if let message { Text(message).font(GBType.text(.footnote)).foregroundStyle(GB.mute).multilineTextAlignment(.center) }
                Button { save() } label: {
                    Label(folderName.isEmpty ? "Choose a folder to save" : "Save to \(folderName)", systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(GB.green)
                HStack(spacing: 10) {
                    ShareLink(item: files.pdfURL) { Label("Share PDF", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    ShareLink(item: files.csvURL) { Label("Share CSV", systemImage: "tablecells").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.bordered)
            }
            .padding()
            .background(Color.card)
        }
        .background(Color.asphalt)
        .navigationTitle(files.report.range.label())
        .navigationBarTitleDisplayMode(.inline)
        .folderPicker(isPresented: $pickFolder) { err in
            if let err { message = err } else { folderName = ReportFolder.displayName; save() }
        }
    }

    private func save() {
        guard ReportFolder.isChosen else { pickFolder = true; return }
        do {
            try ReportFolder.write([(name: files.baseName + ".pdf", data: files.pdf),
                                    (name: files.baseName + ".csv", data: files.csv)])
            message = "Saved \(files.baseName).pdf and .csv to \(folderName)."
        } catch {
            message = "Could not save: \(error.localizedDescription)"
        }
    }
}

struct PDFPreview: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.backgroundColor = UIColor(Color.asphalt)
        v.document = PDFDocument(data: data)
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {}
}

/// Folder picker that remembers the choice. `onDone` gets an error message, or nil on success.
private struct FolderPicker: ViewModifier {
    @Binding var isPresented: Bool
    let onDone: (String?) -> Void

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $isPresented, allowedContentTypes: [.folder]) { picked in
            switch picked {
            case .success(let url):
                do { try ReportFolder.remember(url); onDone(nil) }
                catch { onDone(error.localizedDescription) }
            case .failure(let error):
                onDone(error.localizedDescription)
            }
        }
    }
}

extension View {
    func folderPicker(isPresented: Binding<Bool>, onDone: @escaping (String?) -> Void) -> some View {
        modifier(FolderPicker(isPresented: isPresented, onDone: onDone))
    }
}
