import SwiftUI

struct DailyTargetSettingsView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(HydrationService.self) private var hydrationService
    @Environment(HealthSync.self) private var healthSync
    @Environment(\.dismiss) private var dismiss

    @State private var targetText: String = ""
    @State private var initialTargetText: String = ""
    @State private var currentTargetML: Int = TargetResolver.defaultTargetML
    @State private var weightText: String = ""
    @State private var weightUnit: WeightUnit = .kg
    @State private var didLoadInitial = false
    @State private var errorMessage: String?
    @State private var isLoadingHealthWeight = false
    @State private var healthWeightMessage: String?
    @State private var lastHealthWeightKg: Double?
    @FocusState private var focusedField: Field?

    private enum Field {
        case target
        case weight
    }

    private var trimmedTargetInput: String {
        targetText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var targetValidation: HydrationValidation.ValidationResult {
        HydrationValidation.validateTargetAmount(targetText, unit: settings.unit)
    }

    private var inlineTargetError: String? {
        guard !trimmedTargetInput.isEmpty else {
            return HydrationValidation.ValidationResult.empty.errorMessage(unit: settings.unit)
        }
        return targetValidation.errorMessage(unit: settings.unit)
    }

    private var suggestedTargetML: Int? {
        HydrationValidation.suggestedTargetML(weightInput: weightText, weightUnit: weightUnit)
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Daily target", text: $targetText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .target)
                        .accessibilityLabel(String(localized: "Daily target in \(settings.unit.symbol)"))
                    Text(settings.unit.symbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }

                if let inlineTargetError {
                    Text(inlineTargetError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Target")
            } footer: {
                Text("Applies starting today. Past days keep their existing targets.")
            }

            Section {
                Picker("Weight Unit", selection: $weightUnit) {
                    ForEach(WeightUnit.allCases) { unit in
                        Text(unit.symbol).tag(unit)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    TextField("Body weight", text: $weightText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .weight)
                        .accessibilityLabel(String(localized: "Body weight in \(weightUnit.symbol)"))
                    Text(weightUnit.symbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }

                if settings.healthEnabled && healthSync.isAvailable {
                    Button {
                        Task {
                            await loadHealthWeight(overwriteExisting: true)
                        }
                    } label: {
                        HStack {
                            Text("Use Apple Health Weight")
                            if isLoadingHealthWeight {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isLoadingHealthWeight)

                    if let healthWeightMessage {
                        Text(healthWeightMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if let suggestedTargetML {
                    Button("Use Suggested (\(settings.unit.format(milliliters: suggestedTargetML)))") {
                        targetText = HydrationValidation.editableString(
                            forMilliliters: suggestedTargetML,
                            unit: settings.unit
                        )
                    }
                }
            } header: {
                Text("Weight-Based Suggestion")
            } footer: {
                Text("Estimates ~33 ml per kg of body weight.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Daily Target")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    save()
                }
                .disabled(targetValidation.milliliters == nil)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedField = nil
                }
            }
        }
        .alert(
            "Unable to Save Target",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            ),
            actions: {
                Button("OK", role: .cancel) { errorMessage = nil }
            },
            message: {
                Text(errorMessage ?? "")
            }
        )
        .onAppear {
            guard !didLoadInitial else { return }
            let resolved = (try? TargetResolver.currentTarget(
                calendar: hydrationService.dayCalendar,
                in: hydrationService.context
            )) ?? TargetResolver.defaultTargetML
            currentTargetML = resolved
            let formatted = HydrationValidation.editableString(forMilliliters: resolved, unit: settings.unit)
            initialTargetText = formatted
            targetText = formatted
            didLoadInitial = true
        }
        .task {
            if settings.healthEnabled && healthSync.isAvailable {
                await loadHealthWeight(overwriteExisting: false)
            }
        }
        .onChange(of: weightUnit) { _, newUnit in
            if let lastHealthWeightKg, healthWeightMessage != nil {
                let formatted = HydrationValidation.editableWeightString(forKilograms: lastHealthWeightKg, unit: newUnit)
                healthWeightMessage = String(localized: "Latest Apple Health weight: \(formatted) \(newUnit.symbol).")
            }
        }
    }

    private func loadHealthWeight(overwriteExisting: Bool) async {
        isLoadingHealthWeight = true
        defer { isLoadingHealthWeight = false }

        if let kg = await healthSync.fetchLatestBodyMassKg() {
            lastHealthWeightKg = kg
            let formatted = HydrationValidation.editableWeightString(forKilograms: kg, unit: weightUnit)
            if overwriteExisting || weightText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                weightText = formatted
            }
            healthWeightMessage = String(localized: "Latest Apple Health weight: \(formatted) \(weightUnit.symbol).")
        } else if overwriteExisting || weightText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            healthWeightMessage = String(localized: "No body weight sample found in Apple Health.")
        }
    }

    private func save() {
        let resolvedML: Int
        if trimmedTargetInput == initialTargetText {
            resolvedML = currentTargetML
        } else if let parsedML = targetValidation.milliliters {
            resolvedML = parsedML
        } else {
            return
        }

        do {
            try hydrationService.setDailyTarget(resolvedML)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
