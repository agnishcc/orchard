import SwiftUI

struct EditEntrySheet: View {
    @Environment(\.dismiss) private var dismiss

    let entry: DrinkEntry
    let unit: VolumeUnit
    let allowedRange: ClosedRange<Date>?
    let onSave: (_ amountML: Int, _ timestamp: Date) -> Void

    @State private var amountText: String
    private let initialAmountText: String
    @State private var timestamp: Date
    @FocusState private var isAmountFocused: Bool

    init(
        entry: DrinkEntry,
        unit: VolumeUnit,
        allowedRange: ClosedRange<Date>? = nil,
        onSave: @escaping (_ amountML: Int, _ timestamp: Date) -> Void
    ) {
        self.entry = entry
        self.unit = unit
        self.allowedRange = allowedRange
        self.onSave = onSave

        let initial = HydrationValidation.editableString(forMilliliters: entry.amountML, unit: unit)
        self.initialAmountText = initial
        _amountText = State(initialValue: initial)
        if let allowedRange {
            _timestamp = State(initialValue: min(max(entry.timestamp, allowedRange.lowerBound), allowedRange.upperBound))
        } else {
            _timestamp = State(initialValue: entry.timestamp)
        }
    }

    private var trimmedInput: String {
        amountText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validationResult: HydrationValidation.ValidationResult {
        HydrationValidation.validateDrinkAmount(amountText, unit: unit)
    }

    private var errorMessage: String? {
        guard !trimmedInput.isEmpty else {
            return HydrationValidation.ValidationResult.empty.errorMessage(unit: unit)
        }
        return validationResult.errorMessage(unit: unit)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .focused($isAmountFocused)
                            .accessibilityLabel(String(localized: "Drink amount in \(unit.symbol)"))
                        Text(unit.symbol)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text(entry.presetName ?? String(localized: "Custom"))
                } footer: {
                    Text("Enter an amount up to \(unit.format(milliliters: HydrationValidation.maxDrinkML)).")
                }

                Section("Time") {
                    if let allowedRange {
                        DatePicker(
                            "Time",
                            selection: $timestamp,
                            in: allowedRange,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                    } else {
                        DatePicker(
                            "Time",
                            selection: $timestamp,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edit Drink")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(validationResult.milliliters == nil)
                }
            }
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        let resolvedAmountML: Int
        if trimmedInput == initialAmountText {
            resolvedAmountML = entry.amountML
        } else if let parsedML = validationResult.milliliters {
            resolvedAmountML = parsedML
        } else {
            return
        }
        let resolvedTimestamp: Date
        if let allowedRange {
            resolvedTimestamp = min(max(timestamp, allowedRange.lowerBound), allowedRange.upperBound)
        } else {
            resolvedTimestamp = timestamp
        }
        onSave(resolvedAmountML, resolvedTimestamp)
        dismiss()
    }
}
