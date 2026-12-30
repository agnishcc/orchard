import SwiftUI

struct CustomDrinkSheet: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var amountText = ""
    @FocusState private var isAmountFocused: Bool

    let onSave: (Int) -> Void

    private var trimmedInput: String {
        amountText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validationResult: HydrationValidation.ValidationResult {
        HydrationValidation.validateDrinkAmount(amountText, unit: settings.unit)
    }

    private var errorMessage: String? {
        guard !trimmedInput.isEmpty else { return nil }
        return validationResult.errorMessage(unit: settings.unit)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .focused($isAmountFocused)
                            .accessibilityLabel(String(localized: "Drink amount in \(settings.unit.symbol)"))
                        Text(settings.unit.symbol)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Amount")
                } footer: {
                    Text("Enter an amount up to \(settings.unit.format(milliliters: HydrationValidation.maxDrinkML)).")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Custom Drink")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let amountML = validationResult.milliliters else { return }
                        onSave(amountML)
                        dismiss()
                    }
                    .disabled(validationResult.milliliters == nil)
                }
            }
            .onAppear {
                isAmountFocused = true
            }
        }
        .applyNativeSheetChrome()
    }
}
