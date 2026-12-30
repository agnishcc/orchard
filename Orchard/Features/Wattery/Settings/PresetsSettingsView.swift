import SwiftData
import SwiftUI

struct PresetsSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(WatterySettings.self) private var settings
    @Environment(ReminderScheduler.self) private var reminderScheduler
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Query(sort: \Preset.sortOrder) private var presets: [Preset]

    @State private var showingAddSheet = false
    @State private var editingPreset: Preset?
    @State private var errorMessage: String?

    var body: some View {
        List {
            if presets.isEmpty {
                ContentUnavailableView(
                    "No Presets",
                    systemImage: "cup.and.saucer",
                    description: Text("Tap + to add a quick-add drink preset.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(presets) { preset in
                    Button {
                        editingPreset = preset
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: preset.symbolName)
                                .foregroundStyle(.tint)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            if dynamicTypeSize >= .accessibility1 {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(preset.name)
                                        .foregroundStyle(.primary)
                                    if !preset.showOnToday {
                                        Text("Hidden on Today")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(settings.unit.format(milliliters: preset.amountML))
                                        .font(.body.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.name)
                                        .foregroundStyle(.primary)
                                    if !preset.showOnToday {
                                        Text("Hidden on Today")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(settings.unit.format(milliliters: preset.amountML))
                                    .font(.body.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(String(localized: "Opens preset editor"))
                }
                .onDelete(perform: deletePresets)
                .onMove(perform: movePresets)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Presets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !presets.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAddSheet = true
                } label: {
                    Label("Add Preset", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            PresetEditorSheet(
                preset: nil,
                unit: settings.unit,
                nextSortOrder: (presets.map(\.sortOrder).max() ?? -1) + 1
            )
        }
        .sheet(item: $editingPreset) { preset in
            PresetEditorSheet(
                preset: preset,
                unit: settings.unit,
                nextSortOrder: preset.sortOrder
            )
        }
        .alert(
            "Unable to Update Presets",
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
    }

    private func deletePresets(at offsets: IndexSet) {
        var remaining = presets
        for index in offsets.sorted(by: >) {
            guard remaining.indices.contains(index) else { continue }
            let preset = remaining.remove(at: index)
            modelContext.delete(preset)
        }
        for (index, preset) in remaining.enumerated() {
            preset.sortOrder = index
        }
        do {
            try modelContext.save()
            reminderScheduler.reschedule()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func movePresets(from source: IndexSet, to destination: Int) {
        var reordered = presets
        reordered.move(fromOffsets: source, toOffset: destination)
        for (index, preset) in reordered.enumerated() {
            preset.sortOrder = index
        }
        do {
            try modelContext.save()
            reminderScheduler.reschedule()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct PresetEditorSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(ReminderScheduler.self) private var reminderScheduler
    @Environment(\.appAccentColor) private var accentColor

    private struct SymbolOption: Identifiable {
        let symbolName: String
        let label: String
        var id: String { symbolName }
    }

    private static let symbolOptions: [SymbolOption] = [
        SymbolOption(symbolName: "drop.fill", label: String(localized: "Droplet")),
        SymbolOption(symbolName: "cup.and.saucer.fill", label: String(localized: "Cup")),
        SymbolOption(symbolName: "mug.fill", label: String(localized: "Mug")),
        SymbolOption(symbolName: "waterbottle.fill", label: String(localized: "Water bottle")),
        SymbolOption(symbolName: "wineglass.fill", label: String(localized: "Glass")),
        SymbolOption(symbolName: "takeoutbag.and.cup.and.straw.fill", label: String(localized: "Cup with straw")),
        SymbolOption(symbolName: "flask.fill", label: String(localized: "Flask")),
        SymbolOption(symbolName: "bolt.fill", label: String(localized: "Electrolyte")),
    ]

    let preset: Preset?
    let unit: VolumeUnit
    let nextSortOrder: Int

    @State private var nameText: String
    @State private var amountText: String
    private let initialAmountText: String?
    @State private var symbolName: String
    @State private var showOnToday: Bool
    @State private var errorMessage: String?

    init(preset: Preset?, unit: VolumeUnit, nextSortOrder: Int) {
        self.preset = preset
        self.unit = unit
        self.nextSortOrder = nextSortOrder

        _nameText = State(initialValue: preset?.name ?? "")
        if let preset {
            let formatted = HydrationValidation.editableString(forMilliliters: preset.amountML, unit: unit)
            self.initialAmountText = formatted
            _amountText = State(initialValue: formatted)
        } else {
            self.initialAmountText = nil
            _amountText = State(initialValue: "")
        }
        _symbolName = State(initialValue: preset?.symbolName ?? "drop.fill")
        _showOnToday = State(initialValue: preset?.showOnToday ?? true)
    }

    private var trimmedName: String {
        nameText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedAmount: String {
        amountText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var amountValidation: HydrationValidation.ValidationResult {
        HydrationValidation.validateDrinkAmount(amountText, unit: unit)
    }

    private var amountError: String? {
        guard !trimmedAmount.isEmpty || preset != nil else { return nil }
        return amountValidation.errorMessage(unit: unit)
    }

    private var isValid: Bool {
        !trimmedName.isEmpty && amountValidation.milliliters != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Preset name (e.g. Glass)", text: $nameText)
                    if !nameText.isEmpty && trimmedName.isEmpty {
                        Text("Enter a preset name.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    HStack {
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .accessibilityLabel(String(localized: "Preset amount in \(unit.symbol)"))
                        Text(unit.symbol)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    if let amountError {
                        Text(amountError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Amount")
                } footer: {
                    Text("Up to \(unit.format(milliliters: HydrationValidation.maxDrinkML)).")
                }

                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 10)], spacing: 10) {
                        ForEach(Self.symbolOptions) { option in
                            let isSelected = (option.symbolName == symbolName)
                            Button {
                                symbolName = option.symbolName
                            } label: {
                                Image(systemName: option.symbolName)
                                    .font(.title3)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .tint(isSelected ? accentColor : .secondary)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isSelected ? accentColor : Color.clear, lineWidth: 2)
                            )
                            .accessibilityLabel(option.label)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Toggle("Show on Today", isOn: $showOnToday)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(preset == nil ? String(localized: "New Preset") : String(localized: "Edit Preset"))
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
                    .disabled(!isValid)
                }
            }
            .alert(
                "Unable to Save Preset",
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
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }

        let resolvedAmountML: Int
        if let preset, let initialAmountText, trimmedAmount == initialAmountText {
            resolvedAmountML = preset.amountML
        } else if let parsedML = amountValidation.milliliters {
            resolvedAmountML = parsedML
        } else {
            return
        }

        if let preset {
            preset.name = trimmedName
            preset.amountML = resolvedAmountML
            preset.symbolName = symbolName
            preset.showOnToday = showOnToday
        } else {
            let newPreset = Preset(
                name: trimmedName,
                amountML: resolvedAmountML,
                symbolName: symbolName,
                sortOrder: nextSortOrder,
                showOnToday: showOnToday
            )
            modelContext.insert(newPreset)
        }

        do {
            try modelContext.save()
            reminderScheduler.reschedule()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
