import SwiftUI

/// Edits one entry, or adds one that was missed.
struct CiggyEntrySheet: View {
    enum Mode: Identifiable {
        case add
        case edit(CiggyEntry)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let entry): entry.id.uuidString
            }
        }
    }

    @Environment(CiggyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let entry: CiggyEntry?

    @State private var smokedAt: Date
    @State private var price: String
    @State private var errorMessage: String?
    @State private var showingDeleteConfirmation = false

    init(mode: Mode, currentPrice: Int64?) {
        switch mode {
        case .add:
            entry = nil
            _smokedAt = State(initialValue: .now)
            _price = State(initialValue: CiggyPrice.editable(currentPrice))
        case .edit(let entry):
            self.entry = entry
            _smokedAt = State(initialValue: entry.smokedAt)
            _price = State(initialValue: CiggyPrice.editable(entry.pricePaise))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Time", selection: $smokedAt, in: ...Date.now)
                    EmilyAmountField(title: "Price (₹)", text: $price, prompt: String(localized: "None"))
                } footer: {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    } else {
                        Text("This price is only for this cigarette.")
                    }
                }

                if entry != nil {
                    Section {
                        Button("Delete", role: .destructive) {
                            showingDeleteConfirmation = true
                        }
                        .confirmationDialog(
                            "Delete this cigarette?",
                            isPresented: $showingDeleteConfirmation,
                            titleVisibility: .visible
                        ) {
                            Button("Delete", role: .destructive, action: delete)
                            Button("Cancel", role: .cancel) {}
                        }
                    }
                }
            }
            .navigationTitle(entry == nil ? "Add Cigarette" : "Edit Cigarette")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(entry == nil ? "Add" : "Save", action: save)
                }
            }
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        perform {
            let paise = try CiggyPrice.parse(price)
            if let entry {
                try store.update(id: entry.id, smokedAt: smokedAt, pricePaise: paise)
            } else {
                try store.add(at: smokedAt, pricePaise: paise)
            }
        }
    }

    private func delete() {
        guard let entry else { return }
        perform { try store.delete(id: entry.id) }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
