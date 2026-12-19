import SwiftUI
import SwiftData

/// Business and personal purposes. Built-in ones stay; ones you added can be deleted.
struct PurposesListView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Purpose.sortOrder) private var purposes: [Purpose]
    @State private var newName = ""
    @State private var newKind: Classification = .business

    var body: some View {
        List {
            group(.business)
            group(.personal)
            Section {
                Picker("Kind", selection: $newKind) {
                    Text("Business").tag(Classification.business)
                    Text("Personal").tag(Classification.personal)
                }
                .pickerStyle(.segmented)
                HStack {
                    TextField("Add a purpose", text: $newName)
                        .font(GBType.text(.body))
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .font(GBType.text(.body, .semibold))
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                SettingsHeader("New purpose")
            }
            .listRowBackground(GB.card)
        }
        .asphalt()
        .navigationTitle("Purposes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func group(_ kind: Classification) -> some View {
        let items = purposes.filter { $0.classification == kind }
        return Section {
            ForEach(items) { p in
                HStack(spacing: 12) {
                    Circle().fill(kind == .business ? GB.greenInk : GB.yellow).frame(width: 8, height: 8)
                    Text(p.name).font(GBType.text(.body)).foregroundStyle(GB.paper)
                    Spacer()
                    if p.isBuiltIn { Text("Built in").font(GBType.text(.caption)).foregroundStyle(GB.dim) }
                }
                .deleteDisabled(p.isBuiltIn)
            }
            .onDelete { idx in
                for i in idx where !items[i].isBuiltIn { ctx.delete(items[i]) }
                try? ctx.save()
            }
        } header: {
            SettingsHeader(kind.label)
        }
        .listRowBackground(GB.card)
    }

    private func add() {
        let n = newName.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        ctx.insert(Purpose(name: n, classification: newKind, sortOrder: purposes.count))
        newName = ""
        try? ctx.save()
    }
}
