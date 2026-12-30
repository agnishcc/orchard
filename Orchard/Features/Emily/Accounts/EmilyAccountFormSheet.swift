import SwiftUI

struct EmilyAccountFormSheet: View {
    @Environment(EmilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let editingID: String?

    @State private var name: String
    @State private var issuer: String
    @State private var kind: EmilyAccountKind
    @State private var last4: String
    @State private var statementDay: Int?
    @State private var limit: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var keptMessage: String?

    init(editing account: EmilyAccount?) {
        editingID = account?.id
        _name = State(initialValue: account?.name ?? "")
        _issuer = State(initialValue: account?.issuer ?? "")
        _kind = State(initialValue: account?.kind ?? .creditCard)
        _last4 = State(initialValue: account?.last4 ?? "")
        _statementDay = State(initialValue: account?.statementDay)
        _limit = State(initialValue: account?.creditLimitPaise.map { EmilyMoney.editable($0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text("Name, such as Travel Card"))
                    TextField("Issuer", text: $issuer, prompt: Text("Bank or lender"))
                    Picker("Type", selection: $kind) {
                        ForEach(EmilyAccountKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                }
                Section("Optional") {
                    LabeledContent("Last 4 Digits") {
                        TextField("Last 4 Digits", text: $last4, prompt: Text(verbatim: "0000"))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("Statement Day", selection: $statementDay) {
                        Text("None").tag(Int?.none)
                        ForEach(1...31, id: \.self) { day in
                            Text(verbatim: "\(day)").tag(Int?.some(day))
                        }
                    }
                    EmilyAmountField(title: "Credit Limit (₹)", text: $limit, prompt: String(localized: "None"))
                }
                if let errorMessage {
                    Section {
                        EmilyNotice(message: errorMessage)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(isSaving)
            .navigationTitle(editingID == nil ? "Add Account" : "Edit Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(editingID == nil ? "Add" : "Save", action: save)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
            .alert(
                "Saved, With an Exception",
                isPresented: Binding(get: { keptMessage != nil }, set: { if !$0 { keptMessage = nil } })
            ) {
                Button("OK") { dismiss() }
            } message: {
                Text(keptMessage ?? "")
            }
        }
        .applyNativeSheetChrome()
    }

    private func checkedFields() throws -> EmilyAccountFields {
        let digits = last4.trimmingCharacters(in: .whitespaces)
        guard digits.isEmpty || (digits.utf8.count == 4 && digits.utf8.allSatisfy { (48...57).contains($0) }) else {
            throw EmilyError.rejected(String(localized: "Enter exactly 4 digits, or leave them out."))
        }
        var limitPaise: Int64?
        if !EmilyRule.isBlank(limit) {
            guard let parsed = EmilyMoney.parse(limit) else {
                throw EmilyError.rejected(String(localized: "The credit limit isn't a valid amount."))
            }
            limitPaise = parsed
        }
        return EmilyAccountFields(
            name: try EmilyRule.text(name, String(localized: "Name"), max: 80),
            issuer: try EmilyRule.text(issuer, String(localized: "Issuer"), max: 60),
            kind: kind,
            last4: digits,
            statementDay: statementDay,
            creditLimitPaise: limitPaise
        )
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                let fields = try checkedFields()
                if let editingID {
                    let saved = try await store.updateAccount(id: editingID, fields: fields)
                    let kept = fields.keptByServer(in: saved)
                    if !kept.isEmpty {
                        keptMessage = String(localized: "The server can't clear these yet, so they kept their old values: \(kept.formatted(.list(type: .and))).")
                        return
                    }
                } else {
                    try await store.createAccount(fields)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
