import SwiftUI
import UIKit

/// Picks several instalments due this month, then shows the total before recording them.
struct EmilyBulkPaySheet: View {
    @Environment(EmilyStore.self) private var store
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.dismiss) private var dismiss

    @State private var selection: Set<String> = []
    @State private var isReviewing = false
    /// Frozen when the review opens, so the total can't change under the user.
    @State private var reviewed: [EmilyDueItem] = []
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var selected: [EmilyDueItem] {
        store.dueThisMonth.filter { selection.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.dueThisMonth) { item in
                        choice(item)
                    }
                } footer: {
                    if store.dueThisMonth.count > EmilyBulkItem.limit {
                        Text("The server takes up to \(EmilyBulkItem.limit) at a time.")
                    }
                }
            }
            .overlay {
                if store.dueThisMonth.isEmpty {
                    ContentUnavailableView("Nothing Due This Month", systemImage: "checkmark.circle")
                }
            }
            .navigationTitle("Due This Month")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Review") {
                        reviewed = selected
                        errorMessage = nil
                        isReviewing = true
                    }
                    .disabled(selected.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(selected.isEmpty ? "Select All" : "Deselect All") {
                        selection = selected.isEmpty
                            ? Set(store.dueThisMonth.prefix(EmilyBulkItem.limit).map(\.id))
                            : []
                    }
                }
            }
            .navigationDestination(isPresented: $isReviewing) { review }
        }
        .interactiveDismissDisabled(isSaving)
        .applyNativeSheetChrome()
    }

    private func choice(_ item: EmilyDueItem) -> some View {
        let isSelected = selection.contains(item.id)
        return Button {
            if isSelected {
                selection.remove(item.id)
            } else if selected.count < EmilyBulkItem.limit {
                selection.insert(item.id)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? accentColor : Color.secondary)
                    .accessibilityHidden(true)
                details(item)
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func details(_ item: EmilyDueItem) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.emi.name)
                    .foregroundStyle(Color.primary)
                Text(item.instalment.overdue
                    ? "Overdue since \(EmilyDay.label(item.instalment.dueDate))"
                    : "Due \(EmilyDay.label(item.instalment.dueDate))")
                    .font(.caption)
                    .foregroundStyle(item.instalment.overdue ? EmilyColors.overdue : Color.secondary)
            }
            Spacer(minLength: 8)
            Text(EmilyMoney.format(item.amountPaise))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
        }
    }

    private var review: some View {
        List {
            Section {
                LabeledContent("Total") {
                    Text(EmilyMoney.format(reviewed.reduce(0) { $0 + $1.amountPaise }))
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.primary)
                }
                LabeledContent("Instalments", value: "\(reviewed.count)")
            } footer: {
                Text("Each one is recorded as paid today. The server records all of them or none.")
            }
            if let errorMessage {
                Section {
                    EmilyNotice(message: errorMessage)
                }
            }
            Section {
                ForEach(reviewed) { item in
                    details(item)
                }
            }
        }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSaving)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button("Mark Paid", action: save)
                        .fontWeight(.semibold)
                }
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
                try await store.markPaid(reviewed.map(\.request))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                errorMessage = Self.explain(error)
            }
        }
    }

    private static func explain(_ error: any Error) -> String {
        let outcome = (error as? EmilyError)?.isDefinitiveRejection == true
            ? String(localized: "None of these were recorded, because the server refuses them all if one can't be saved.")
            : String(localized: "Either all of these were recorded or none. You can try again; they won't be recorded twice.")
        return "\(error.localizedDescription)\n\n\(outcome)"
    }
}
