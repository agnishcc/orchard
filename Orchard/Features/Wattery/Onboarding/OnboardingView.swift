import SwiftUI

struct OnboardingView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(HydrationService.self) private var hydrationService
    @Environment(HealthSync.self) private var healthSync
    @Environment(\.appAccentColor) private var accentColor

    @State private var targetText: String = ""
    @State private var weightText: String = ""
    @State private var weightUnit: WeightUnit = .kg
    @State private var errorMessage: String?
    @State private var didInitializeTarget = false
    @State private var isConnectingHealth = false
    @State private var isLoadingHealthWeight = false
    @State private var healthStatusMessage: String?
    @State private var healthWeightMessage: String?
    @State private var lastHealthWeightKg: Double?
    @FocusState private var focusedField: Field?

    private enum Field {
        case weight
        case target
    }

    private var targetValidation: HydrationValidation.ValidationResult {
        HydrationValidation.validateTargetAmount(targetText, unit: settings.unit)
    }

    private var inlineTargetError: String? {
        let trimmed = targetText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return targetValidation.errorMessage(unit: settings.unit)
    }

    private var suggestedTargetML: Int? {
        HydrationValidation.suggestedTargetML(weightInput: weightText, weightUnit: weightUnit)
    }

    var body: some View {
        @Bindable var settings = settings

        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(accentColor)
                            .frame(width: 56, height: 56)
                            .liquidGlassCircle(tint: accentColor.opacity(0.18))
                            .accessibilityHidden(true)

                        Text("Welcome to Wattery")
                            .font(.title.bold())
                            .multilineTextAlignment(.center)

                        Text("Set your preferred units and daily hydration goal to get started.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }

                Section {
                    Picker("Volume Unit", selection: $settings.unit) {
                        ForEach(VolumeUnit.allCases) { unit in
                            Text(unit.symbol).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Units")
                } footer: {
                    Text("You can change units anytime in Settings.")
                }

                if healthSync.isAvailable {
                    Section {
                        if settings.healthEnabled {
                            LabeledContent("Apple Health", value: "Connected")
                        } else {
                            Button {
                                connectAppleHealth()
                            } label: {
                                HStack {
                                    Text("Connect Apple Health")
                                    if isConnectingHealth {
                                        Spacer()
                                        ProgressView()
                                    }
                                }
                            }
                            .disabled(isConnectingHealth)
                        }

                        if let healthStatusMessage {
                            Text(healthStatusMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Apple Health")
                    } footer: {
                        Text("Optional. Syncs logged water intake and reads body weight to suggest a daily target.")
                    }
                }

                Section {
                    Picker("Weight Unit", selection: $weightUnit) {
                        ForEach(WeightUnit.allCases) { unit in
                            Text(unit.symbol).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        TextField("Body weight (optional)", text: $weightText)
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
                    Text("Target Suggestion")
                } footer: {
                    Text("Optional. Estimates ~33 ml per kg of body weight.")
                }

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
                    Text("Daily Target")
                } footer: {
                    Text("Enter a goal up to \(settings.unit.format(milliliters: HydrationValidation.maxTargetML)).")
                }
            }
            .listSectionSpacing(8)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .appSwitcherToolbar()
            .safeAreaInset(edge: .bottom) {
                Button {
                    completeOnboarding()
                } label: {
                    Text("Get Started")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .liquidGlassPrimary()
                .disabled(targetValidation.milliliters == nil)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)
            }
            .toolbar {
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
                if !didInitializeTarget {
                    targetText = HydrationValidation.editableString(
                        forMilliliters: TargetResolver.defaultTargetML,
                        unit: settings.unit
                    )
                    didInitializeTarget = true
                }
            }
            .task {
                if settings.healthEnabled && healthSync.isAvailable {
                    await loadHealthWeight(overwriteExisting: false)
                }
            }
            .onChange(of: weightUnit) { _, newUnit in
                if let lastHealthWeightKg, healthWeightMessage != nil {
                    let formatted = HydrationValidation.editableWeightString(forKilograms: lastHealthWeightKg, unit: newUnit)
                    healthWeightMessage = String(localized: "Loaded \(formatted) \(newUnit.symbol) from Apple Health.")
                }
            }
            .onChange(of: settings.unit) { oldUnit, newUnit in
                if let ml = HydrationValidation.validateTargetAmount(targetText, unit: oldUnit).milliliters {
                    targetText = HydrationValidation.editableString(forMilliliters: ml, unit: newUnit)
                }
            }
        }
    }

    private func connectAppleHealth() {
        isConnectingHealth = true
        healthStatusMessage = nil
        healthWeightMessage = nil
        Task {
            defer { isConnectingHealth = false }
            let granted = await healthSync.requestAuthorization()
            guard granted else {
                settings.healthEnabled = false
                healthStatusMessage = healthSync.authorizationProblem
                    ?? String(localized: "Apple Health access wasn't granted. You can still enter your weight manually or enable Health later in Settings.")
                return
            }
            settings.healthEnabled = true
            await loadHealthWeight(overwriteExisting: true)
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
            healthWeightMessage = String(localized: "Loaded \(formatted) \(weightUnit.symbol) from Apple Health.")
        } else {
            healthWeightMessage = String(localized: "Connected, but no weight sample was found in Apple Health. You can enter your weight manually.")
        }
    }

    private func completeOnboarding() {
        guard let targetML = targetValidation.milliliters else { return }
        do {
            try hydrationService.setDailyTarget(targetML)
            settings.onboardingCompleted = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
