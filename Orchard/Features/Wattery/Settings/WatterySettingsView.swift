import SwiftData
import SwiftUI

struct WatterySettingsView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(HydrationService.self) private var hydrationService
    @Environment(ReminderScheduler.self) private var reminderScheduler
    @Environment(HealthSync.self) private var healthSync
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \Preset.sortOrder) private var presets: [Preset]

    @State private var currentTargetML: Int = TargetResolver.defaultTargetML
    @State private var isRequestingHealthPermission = false
    @State private var healthStatusMessage: String?
    #if DEBUG
    @State private var debugStatusMessage: String?
    @State private var showingClearDataConfirmation = false
    #endif

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section("Hydration") {
                NavigationLink {
                    DailyTargetSettingsView()
                        .watteryAccent()
                } label: {
                    settingsSummaryRow(
                        title: "Daily Target",
                        systemImage: "target",
                        value: settings.unit.format(milliliters: currentTargetML)
                    )
                }

                Picker(selection: $settings.unit) {
                    ForEach(VolumeUnit.allCases) { unit in
                        Text(unit.symbol).tag(unit)
                    }
                } label: {
                    Label("Units", systemImage: "ruler")
                }
                .adaptiveSettingsPickerStyle(dynamicTypeSize: dynamicTypeSize)

                NavigationLink {
                    PresetsSettingsView()
                        .watteryAccent()
                } label: {
                    settingsSummaryRow(
                        title: "Presets",
                        systemImage: "square.grid.2x2",
                        value: "\(presets.count)"
                    )
                }
            }

            Section("Appearance") {
                NavigationLink {
                    WatteryThemeSettingsView()
                        .watteryAccent()
                } label: {
                    themeSummaryRow
                }
            }

            Section("Reminders") {
                NavigationLink {
                    RemindersSettingsView()
                        .watteryAccent()
                } label: {
                    settingsSummaryRow(
                        title: "Smart Reminders",
                        systemImage: "bell.badge",
                        value: remindersSummary
                    )
                }
            }

            if healthSync.isAvailable {
                Section {
                    Toggle(isOn: healthToggleBinding) {
                        Label("Apple Health", systemImage: "heart.fill")
                    }
                    .disabled(isRequestingHealthPermission)

                    if let healthStatusMessage {
                        Text(healthStatusMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Orchard saves logged water intake to Apple Health and reads your body weight for target suggestions. Turning this off stops future sync and leaves existing Health samples intact.")
                }
            } else {
                Section {
                    LabeledContent {
                        Text("Unavailable")
                    } label: {
                        Label("Apple Health", systemImage: "heart.fill")
                    }
                    .foregroundStyle(.secondary)
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Apple Health is not available on this device.")
                }
            }

            Section {
                Picker(selection: $settings.dayStartHour) {
                    ForEach(DayCalendar.validStartHourRange, id: \.self) { hour in
                        Text(formattedHour(hour)).tag(hour)
                    }
                } label: {
                    Label("Day Starts At", systemImage: "clock")
                }
                .adaptiveSettingsPickerStyle(dynamicTypeSize: dynamicTypeSize)
            } header: {
                Text("Day Boundary")
            } footer: {
                Text("Drinks logged before this hour count toward the previous day.")
            }

            #if DEBUG
            Section {
                Button("Seed 2 Years of Data") {
                    seedDebugData()
                }

                Button("Clear All Drink Data", role: .destructive) {
                    showingClearDataConfirmation = true
                }

                if let debugStatusMessage {
                    Text(debugStatusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Developer")
            } footer: {
                Text("Generates ~730 days of synthetic drinks and target history for performance testing.")
            }
            #endif
        }
        .navigationTitle(MiniApp.wattery.title)
        .navigationBarTitleDisplayMode(.inline)
        #if DEBUG
        .confirmationDialog(
            "Clear all drink history and target changes?",
            isPresented: $showingClearDataConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear All Drink Data", role: .destructive) {
                clearDebugData()
            }
            Button("Cancel", role: .cancel) {}
        }
        #endif
        .onAppear {
            refreshTarget()
        }
        .onChange(of: hydrationService.changeRevision) { _, _ in
            refreshTarget()
        }
        .onChange(of: settings.dayStartHour) { _, _ in
            refreshTarget()
        }
    }

    private var healthToggleBinding: Binding<Bool> {
        Binding(
            get: { settings.healthEnabled },
            set: { newValue in
                handleHealthToggleChange(newValue)
            }
        )
    }

    private func handleHealthToggleChange(_ enabled: Bool) {
        guard enabled else {
            settings.healthEnabled = false
            healthStatusMessage = nil
            return
        }

        isRequestingHealthPermission = true
        healthStatusMessage = nil
        Task {
            defer { isRequestingHealthPermission = false }
            let granted = await healthSync.requestAuthorization()
            if granted {
                settings.healthEnabled = true
                await healthSync.retryPendingSyncs()
            } else {
                settings.healthEnabled = false
                healthStatusMessage = healthSync.authorizationProblem
                    ?? String(localized: "Water write access wasn't granted. You can enable Orchard in the Health app.")
            }
        }
    }

    private func refreshTarget() {
        currentTargetML = (try? TargetResolver.currentTarget(
            calendar: hydrationService.dayCalendar,
            in: hydrationService.context
        )) ?? TargetResolver.defaultTargetML
    }

    private var remindersSummary: String {
        guard settings.remindersEnabled, reminderScheduler.authorizationStatus != .denied else {
            return String(localized: "Off")
        }
        guard settings.reminderWindowEndMinutes > settings.reminderWindowStartMinutes else {
            return String(localized: "Invalid")
        }
        if let match = RemindersSettingsView.intervalOptions.first(where: { $0.minutes == settings.reminderIntervalMinutes }) {
            return String(localized: "Every \(match.label)")
        }
        return String(localized: "Every \(settings.reminderIntervalMinutes) min")
    }

    @ViewBuilder
    private var themeSummaryRow: some View {
        let swatch = Circle()
            .fill(settings.theme.color)
            .frame(width: 14, height: 14)
            .overlay(
                Circle()
                    .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.75)
            )
            .accessibilityHidden(true)

        if dynamicTypeSize >= .accessibility1 {
            VStack(alignment: .leading, spacing: 4) {
                Label("Theme", systemImage: "paintpalette")
                HStack(spacing: 6) {
                    swatch
                    Text(settings.theme.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            LabeledContent {
                HStack(spacing: 6) {
                    swatch
                    Text(settings.theme.title)
                }
            } label: {
                Label("Theme", systemImage: "paintpalette")
            }
        }
    }

    @ViewBuilder
    private func settingsSummaryRow(
        title: LocalizedStringKey,
        systemImage: String,
        value: String
    ) -> some View {
        if dynamicTypeSize >= .accessibility1 {
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: systemImage)
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            LabeledContent {
                Text(value)
            } label: {
                Label(title, systemImage: systemImage)
            }
        }
    }

    private func formattedHour(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    #if DEBUG
    private func seedDebugData() {
        do {
            let count = try DebugDataSeeder.seedTwoYears(using: hydrationService)
            debugStatusMessage = "Seeded \(count) entries across 730 days."
        } catch {
            debugStatusMessage = "Seed failed: \(error.localizedDescription)"
        }
    }

    private func clearDebugData() {
        do {
            try DebugDataSeeder.clearAllDrinkData(using: hydrationService)
            debugStatusMessage = "Cleared all drink entries and target history."
        } catch {
            debugStatusMessage = "Clear failed: \(error.localizedDescription)"
        }
    }
    #endif
}
