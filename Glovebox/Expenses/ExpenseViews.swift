import SwiftUI
import SwiftData

/// The Expenses block inside a drive: each parking, toll, gas or other cost with its receipt.
struct DriveExpensesSection: View {
    let drive: Drive
    @State private var editing: Expense?
    @State private var adding = false

    private var sorted: [Expense] { drive.expenses.sorted { $0.date < $1.date } }

    var body: some View {
        Section {
            ForEach(sorted) { e in
                Button { editing = e } label: {
                    HStack {
                        Image(systemName: e.kind.symbol).foregroundStyle(Color.businessBright).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.kind.label).foregroundStyle(Color.paper)
                            if !e.note.isEmpty { Text(e.note).font(GBType.text(.caption)).foregroundStyle(GB.mute).lineLimit(1) }
                        }
                        Spacer()
                        if !e.receiptFile.isEmpty {
                            Image(systemName: "doc.text.image").foregroundStyle(GB.mute).accessibilityLabel("Has receipt")
                        }
                        Text(Fmt.money(e.amount)).font(GBType.display(16, .extraBold)).foregroundStyle(Color.paper)
                    }
                }
            }
            Button { adding = true } label: { Label("Add parking, toll or gas", systemImage: "plus.circle") }
        } header: {
            Text("Expenses")
        } footer: {
            let t = drive.expenseTotals
            if t.totalCents > 0 {
                Text("Total \(ReportFormat.money(cents: t.totalCents)). Expenses show in reports next to the mileage value, not inside it.")
            }
        }
        .sheet(item: $editing) { e in NavigationStack { ExpenseEditorView(drive: drive, expense: e) } }
        .sheet(isPresented: $adding) { NavigationStack { ExpenseEditorView(drive: drive, expense: nil) } }
    }
}

struct ExpenseEditorView: View {
    let drive: Drive
    let expense: Expense?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    @State private var kind: ExpenseKind = .parking
    @State private var amountText = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var receipt = ""
    @State private var loaded = false

    private var amount: Double? { parseAmount(amountText) }

    var body: some View {
        Form {
            Section {
                Picker("Kind", selection: $kind) {
                    ForEach(ExpenseKind.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack {
                    Text("Amount $")
                    TextField("0.00", text: $amountText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                DatePicker("Date", selection: $date)
                TextField("Note (optional)", text: $note)
            }
            Section {
                PhotoField(title: "Receipt", file: $receipt)
            } header: { Text("Receipt") } footer: {
                Text("Photos stay on this phone, in Glovebox's own storage.")
            }
            if let expense {
                Section {
                    Button("Delete expense", role: .destructive) {
                        ctx.delete(expense)
                        try? ctx.save()
                        dismiss()
                    }
                }
            }
        }
        .asphalt()
        .navigationTitle(expense == nil ? "Add expense" : "Expense")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled((amount ?? 0) <= 0) }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let e = expense {
                kind = e.kind; amountText = String(format: "%.2f", e.amount); date = e.date
                note = e.note; receipt = e.receiptFile
            } else {
                date = drive.endDate
            }
        }
    }

    private func save() {
        let e = expense ?? Expense(kind: kind, amount: 0)
        e.kind = kind
        e.amount = amount ?? 0
        e.date = date
        e.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        e.receiptFile = receipt
        if expense == nil {
            ctx.insert(e)
            e.drive = drive
        }
        try? ctx.save()
        dismiss()
    }
}
