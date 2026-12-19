import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// A zip file the system "Save to Files" sheet can write.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Settings > Backup and restore.
struct BackupView: View {
    @Environment(\.modelContext) private var ctx
    @AppStorage(AutoBackup.frequencyKey) private var frequencyRaw = BackupFrequency.off.rawValue
    @AppStorage(ReportFolder.nameKey) private var folderName = ""
    @State private var busy = false
    @State private var made: (data: Data, counts: BackupCounts, url: URL)?
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: BackupPackage?
    @State private var pendingNew = 0
    @State private var askMode = false
    @State private var askReplace = false
    @State private var message: String?
    @State private var autoStatus = AutoBackup.status

    var body: some View {
        Form {
            Section {
                Button { Task { await make() } } label: {
                    Label(busy ? "Working…" : "Make a backup file", systemImage: "externaldrive.badge.plus")
                }
                .disabled(busy)
                if let made {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(made.url.lastPathComponent).font(GBType.text(.subheadline, .semibold))
                        Text("\(made.counts.summary) · \(ByteCountFormatter.string(fromByteCount: Int64(made.data.count), countStyle: .file))")
                            .font(GBType.text(.caption)).foregroundStyle(GB.mute)
                    }
                    .accessibilityElement(children: .combine)
                    Button { exporting = true } label: { Label("Save to Files…", systemImage: "folder") }
                    ShareLink(item: made.url) { Label("Share…", systemImage: "square.and.arrow.up") }
                    if ReportFolder.isChosen {
                        Button { Task { await saveToFolder(made.data) } } label: {
                            Label("Save to \(folderName)", systemImage: "folder.fill")
                        }
                    }
                }
            } header: {
                Text("Back up")
            } footer: {
                Text("One file with every drive and route, vehicle, odometer reading, place, client, purpose, expense, receipt and odometer photo, and your settings. Keep it in iCloud Drive or on a computer: a sideloaded app's data is lost if the app is ever deleted.")
            }
            .listRowBackground(Color.card)

            Section {
                Picker("Automatic backup", selection: $frequencyRaw) {
                    ForEach(BackupFrequency.allCases) { f in Text(f.title).tag(f.rawValue) }
                }
                if frequencyRaw != BackupFrequency.off.rawValue {
                    if ReportFolder.isChosen {
                        LabeledContent("Saved in", value: folderName)
                        if let last = AutoBackup.last {
                            LabeledContent("Last backup", value: last.formatted(date: .abbreviated, time: .shortened))
                        }
                        if !autoStatus.isEmpty { Text(autoStatus).font(GBType.text(.footnote)).foregroundStyle(GB.mute) }
                        Button("Back up to this folder now") { Task { await autoNow() } }.disabled(busy)
                    } else {
                        Text("Choose a Files folder under Reports first. Automatic backups go into the same folder.")
                            .font(GBType.text(.footnote)).foregroundStyle(Color.personal)
                        NavigationLink("Reports and saved folder") { ReportsView() }
                    }
                }
            } header: {
                Text("Automatic")
            } footer: {
                Text("Made when you open the app after a week (or a month) has passed. The newest 4 are kept in the folder; older ones named \"Glovebox backup …\" are removed.")
            }
            .listRowBackground(Color.card)

            Section {
                Button { importing = true } label: { Label("Restore from a backup file…", systemImage: "arrow.counterclockwise") }
                    .disabled(busy)
            } header: {
                Text("Restore")
            } footer: {
                Text("Adding what's missing is the default: nothing on this phone is changed or removed. Replacing everything asks first and saves a copy of this phone's data before it starts.")
            }
            .listRowBackground(Color.card)
        }
        .asphalt()
        .navigationTitle("Backup and restore")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: BackupDocument(data: made?.data ?? Data()), contentType: .zip,
                      defaultFilename: made?.url.deletingPathExtension().lastPathComponent ?? "Glovebox backup") { result in
            if case .failure(let e) = result { message = "Could not save: \(e.localizedDescription)" }
            else { message = "Saved." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip]) { result in
            Task { await pick(result) }
        }
        .confirmationDialog(pendingTitle, isPresented: $askMode, titleVisibility: .visible) {
            Button("Add what's missing") { Task { await finish(replace: false) } }
            Button("Replace everything on this phone…", role: .destructive) { askReplace = true }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text(pendingMessage)
        }
        .alert("Replace everything?", isPresented: $askReplace) {
            Button("Replace", role: .destructive) { Task { await finish(replace: true) } }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text("All drives, vehicles, places, clients, expenses and photos on this phone are erased and replaced with the backup's. A copy of the current data is saved first in Files > On My iPhone > Glovebox > Glovebox backups (Before restore).")
        }
        .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var pendingTitle: String {
        guard let p = pending else { return "Restore" }
        return "Backup from \(p.manifest.createdAt.formatted(date: .abbreviated, time: .shortened))"
    }

    private var pendingMessage: String {
        guard let p = pending else { return "" }
        var t = "Contains \(p.manifest.counts.summary). Adding would bring in \(pendingNew) drive\(pendingNew == 1 ? "" : "s") this phone doesn't have."
        if !p.missingPhotos.isEmpty { t += " \(p.missingPhotos.count) photo(s) are missing from the file." }
        return t
    }

    private func make() async {
        busy = true
        defer { busy = false }
        do {
            let r = try await BackupService.makeFile(ctx)
            made = (r.data, r.counts, try BackupFiles.tempFile(r.data))
        } catch {
            message = "Could not make the backup: \(error.localizedDescription)"
        }
    }

    private func saveToFolder(_ data: Data) async {
        do {
            try ReportFolder.write([(name: BackupNaming.fileName(for: .now), data: data)])
            message = "Saved to \(folderName)."
        } catch { message = "Could not save: \(error.localizedDescription)" }
    }

    private func autoNow() async {
        busy = true
        defer { busy = false }
        _ = await AutoBackup.backupNow(ctx)
        autoStatus = AutoBackup.status
    }

    private func pick(_ result: Result<URL, Error>) async {
        switch result {
        case .failure(let e): message = "Could not open the file: \(e.localizedDescription)"
        case .success(let url):
            busy = true
            defer { busy = false }
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            do {
                let bytes = try Data(contentsOf: url)
                let pkg = try await BackupService.open(bytes)
                pending = pkg
                pendingNew = BackupService.newDrivesCount(pkg, ctx)
                askMode = true
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func finish(replace: Bool) async {
        guard let pkg = pending else { return }
        busy = true
        defer { busy = false; pending = nil }
        if replace {
            guard let safety = try? await BackupService.makeFile(ctx), BackupFiles.saveSafetyCopy(safety.data) else {
                message = "Could not save a safety copy first, so nothing was replaced."
                return
            }
        }
        let added = BackupService.restore(pkg, replace: replace, in: ctx)
        made = nil
        message = replace ? "Restored. This phone now has the backup's data (\(added) drives)."
                          : "Done. Added \(added) drive\(added == 1 ? "" : "s"); everything already here was left alone."
    }
}
