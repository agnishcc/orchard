import SwiftUI
import UIKit

/// Adds an EMI, or edits one.
struct EmilyEMIFormSheet: View {
    @Environment(EmilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let editingID: String?

    @State private var draft: EmilyEMIDraft
    @State private var version: Int?
    /// One key for every try from this sheet, so a retry can't add the EMI twice.
    @State private var idempotencyKey = UUID().uuidString
    @State private var newTagName = ""
    @State private var newTagColor = EmilyColors.tagHexes[0]
    @State private var isSaving = false
    @State private var isAddingTag = false
    @State private var errorMessage: String?
    @State private var isOutdated = false
    @State private var keptMessage: String?

    init(editing emi: EmilyEMI?, startMonth: EmilyMonth? = nil) {
        editingID = emi?.id
        let month = startMonth ?? EmilyMonth(day: EmilyDay.serverToday()) ?? EmilyMonth(year: 2026, month: 1)!
        _draft = State(initialValue: emi.map { EmilyEMIDraft($0) } ?? EmilyEMIDraft(startMonth: month))
        _version = State(initialValue: emi?.version)
    }

    private var accountChoices: [EmilyAccount] {
        store.accounts.filter { !$0.isArchived || $0.id == draft.accountID }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Section {
                        EmilyNotice(message: errorMessage)
                        if isOutdated {
                            Button("Load Latest Version", action: loadLatest)
                        }
                    } footer: {
                        if isOutdated {
                            Text("Your changes in this form are replaced.")
                        }
                    }
                }

                Section {
                    TextField("Name", text: $draft.name, prompt: Text("Name, such as Laptop"))
                    TextField("Merchant", text: $draft.merchant, prompt: Text("Merchant or lender"))
                    EmilyAmountField(title: "Monthly Amount (₹)", text: $draft.amount)
                    LabeledContent("Months") {
                        TextField("Months", text: $draft.duration, prompt: Text(verbatim: "12"))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    EmilyMonthPicker(title: "First Month", month: $draft.startMonth)
                    Picker("Due Day", selection: $draft.dueDay) {
                        ForEach(1...31, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                    }
                } footer: {
                    if draft.dueDay > 28 {
                        Text("In shorter months it's due on the last day.")
                    }
                }

                Section("Paid For") {
                    Picker("Paid For", selection: $draft.beneficiary) {
                        Text("Me").tag(EmilyBeneficiary.me)
                        Text("Someone Else").tag(EmilyBeneficiary.other)
                    }
                    .pickerStyle(.segmented)
                    if draft.beneficiary == .other {
                        TextField("Their name", text: $draft.beneficiaryName)
                    }
                }

                Section("Account") {
                    Picker("Account", selection: $draft.accountID) {
                        Text("None").tag(String?.none)
                        ForEach(accountChoices) { account in
                            Text(account.label).tag(String?.some(account.id))
                        }
                    }
                }

                tagsSection

                Section {
                    Toggle("No-Cost EMI", isOn: $draft.isNoCost)
                    EmilyAmountField(title: "Principal (₹)", text: $draft.principal, prompt: String(localized: "Optional"))
                    if !draft.isNoCost {
                        EmilyAmountField(title: "Interest Rate (% a year)", text: $draft.rate, prompt: String(localized: "Optional"))
                    }
                    EmilyAmountField(title: "Processing Fee (₹)", text: $draft.fee)
                } header: {
                    Text("Cost")
                }

                Section("Note") {
                    TextField("Note", text: $draft.note, prompt: Text("Optional"), axis: .vertical)
                        .lineLimit(2...6)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(isSaving)
            .navigationTitle(editingID == nil ? "Add EMI" : "Edit EMI")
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
                            .disabled(isOutdated)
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

    private var tagsSection: some View {
        Section("Tags") {
            ForEach(store.tags) { tag in
                let isSelected = draft.tagIDs.contains(tag.id)
                Button {
                    if isSelected {
                        draft.tagIDs.remove(tag.id)
                    } else {
                        draft.tagIDs.insert(tag.id)
                    }
                } label: {
                    HStack {
                        Circle()
                            .fill(EmilyColors.tag(tag.color))
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(tag.name)
                            .foregroundStyle(Color.primary)
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            if store.allows(.tagsWrite) {
                HStack {
                    Menu {
                        Picker("Tag Color", selection: $newTagColor) {
                            ForEach(Array(EmilyColors.tagHexes.enumerated()), id: \.element) { index, hex in
                                Label("Color \(index + 1)", systemImage: "circle.fill")
                                    .tint(EmilyColors.tag(hex))
                                    .tag(hex)
                            }
                        }
                    } label: {
                        Circle()
                            .fill(EmilyColors.tag(newTagColor))
                            .frame(width: 22, height: 22)
                    }
                    .accessibilityLabel("Tag Color")
                    TextField("New tag", text: $newTagName)
                        .onSubmit { addTag() }
                    Button("Add", action: addTag)
                        .buttonStyle(.borderless)
                        .disabled(isAddingTag || EmilyRule.isBlank(newTagName))
                }
            }
        }
    }

    private func addTag() {
        guard !isAddingTag, !EmilyRule.isBlank(newTagName) else { return }
        isAddingTag = true
        errorMessage = nil
        Task {
            defer { isAddingTag = false }
            do {
                let name = try EmilyRule.text(newTagName, String(localized: "Tag"), max: 40)
                let tag = try await store.createTag(name: name, color: newTagColor)
                draft.tagIDs.insert(tag.id)
                newTagName = ""
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                let fields = try draft.fields(expectedVersion: version)
                if let editingID {
                    let saved = try await store.updateEMI(id: editingID, fields: fields)
                    let kept = fields.keptByServer(in: saved)
                    if !kept.isEmpty {
                        keptMessage = String(localized: "The server can't clear these yet, so they kept their old values: \(kept.formatted(.list(type: .and))).")
                        return
                    }
                } else {
                    try await store.createEMI(fields, idempotencyKey: idempotencyKey)
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                isOutdated = (error as? EmilyError)?.isVersionConflict == true
                errorMessage = error.localizedDescription
            }
        }
    }

    private func loadLatest() {
        guard let editingID, !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let latest = try await store.latestEMI(id: editingID)
                draft = EmilyEMIDraft(latest)
                version = latest.version
                isOutdated = false
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
