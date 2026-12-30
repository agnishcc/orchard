import SwiftData
import SwiftUI

struct DayDetailView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(HydrationService.self) private var hydrationService
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.appAccentColor) private var accentColor

    let day: HydrationDay

    @State private var entries: [DrinkEntry] = []
    @State private var targetML: Int = TargetResolver.defaultTargetML
    @State private var showingAddSheet = false
    @State private var editingEntry: DrinkEntry?
    @State private var errorMessage: String?

    private var dayCalendar: DayCalendar {
        hydrationService.dayCalendar
    }

    private var dayInterval: DateInterval {
        dayCalendar.interval(for: day)
    }

    private var allowedDateRange: ClosedRange<Date> {
        let start = dayInterval.start
        let latest = dayInterval.end.addingTimeInterval(-60)
        return start...max(start, latest)
    }

    private var totalML: Int {
        entries.reduce(0) { $0 + $1.amountML }
    }

    private var remainingML: Int {
        max(0, targetML - totalML)
    }

    private var surplusML: Int {
        max(0, totalML - targetML)
    }

    private var percentage: Double {
        guard targetML > 0 else { return 0 }
        return Double(totalML) / Double(targetML)
    }

    private var percentageInteger: Int {
        Int((percentage * 100).rounded())
    }

    private var navigationTitleText: String {
        let today = dayCalendar.today()
        if day == today {
            return String(localized: "Today")
        }
        if day == dayCalendar.addingDays(-1, to: today) {
            return String(localized: "Yesterday")
        }
        return formattedDayDate(style: .abbreviated)
    }

    var body: some View {
        List {
            summarySection
            entriesSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAddSheet = true
                } label: {
                    Label("Add Entry", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddDayEntrySheet(
                day: day,
                dayCalendar: dayCalendar,
                unit: settings.unit,
                allowedRange: allowedDateRange
            ) { amountML, timestamp, preset in
                addEntry(amountML: amountML, timestamp: timestamp, preset: preset)
            }
        }
        .sheet(item: $editingEntry) { entry in
            EditEntrySheet(
                entry: entry,
                unit: settings.unit,
                allowedRange: allowedDateRange
            ) { amountML, timestamp in
                updateEntry(entry, amountML: amountML, timestamp: timestamp)
            }
        }
        .alert(
            "Unable to Save",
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
            loadData()
        }
        .onChange(of: hydrationService.changeRevision) { _, _ in
            loadData()
        }
        .onChange(of: settings.dayStartHour) { _, _ in
            loadData()
        }
    }

    private var summarySection: some View {
        Section {
            HydrationSummaryCard(
                totalML: totalML,
                targetML: targetML,
                percentage: percentage,
                percentageInteger: percentageInteger,
                remainingML: remainingML,
                surplusML: surplusML,
                unit: settings.unit,
                subtitle: formattedDayDate(style: .complete)
            )
            .listRowInsets(EdgeInsets(top: 6, leading: 2, bottom: 6, trailing: 2))
            .listRowBackground(Color.clear)
        }
    }

    private var entriesSection: some View {
        Section("Drinks") {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label("No Drinks Logged", systemImage: "drop")
                } description: {
                    Text("Tap + to add a drink for this day.")
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } else {
                ForEach(entries) { entry in
                    Button {
                        editingEntry = entry
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "drop.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(accentColor)
                                .frame(width: 30, height: 30)
                                .background(accentColor.opacity(0.12), in: Circle())
                                .accessibilityHidden(true)

                            if dynamicTypeSize >= .accessibility1 {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.presetName ?? String(localized: "Custom"))
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(entry.timestamp.formatted(date: .omitted, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(settings.unit.format(milliliters: entry.amountML))
                                        .font(.body.weight(.medium).monospacedDigit())
                                        .foregroundStyle(.primary)
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.presetName ?? String(localized: "Custom"))
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(entry.timestamp.formatted(date: .omitted, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Text(settings.unit.format(milliliters: entry.amountML))
                                    .font(.body.weight(.medium).monospacedDigit())
                                    .foregroundStyle(.primary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(String(localized: "Opens drink editor"))
                }
                .onDelete(perform: deleteEntries)
            }
        }
    }

    private func loadData() {
        let interval = dayInterval
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        entries = (try? hydrationService.context.fetch(descriptor)) ?? []
        targetML = (try? TargetResolver.target(for: day, in: hydrationService.context))
            ?? TargetResolver.defaultTargetML
    }

    private func addEntry(amountML: Int, timestamp: Date, preset: Preset?) {
        do {
            try hydrationService.add(
                amountML: amountML,
                at: timestamp,
                preset: preset,
                source: .app
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateEntry(_ entry: DrinkEntry, amountML: Int, timestamp: Date) {
        do {
            try hydrationService.update(entry: entry, amountML: amountML, timestamp: timestamp)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteEntries(at offsets: IndexSet) {
        for index in offsets {
            guard entries.indices.contains(index) else { continue }
            do {
                try hydrationService.delete(entry: entries[index])
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func formattedDayDate(style: Date.FormatStyle.DateStyle) -> String {
        let noon = dayCalendar.calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        ) ?? day.canonicalUTCDate
        return noon.formatted(date: style, time: .omitted)
    }
}

private struct AddDayEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accentColor
    @Query(sort: \Preset.sortOrder) private var presets: [Preset]

    let day: HydrationDay
    let dayCalendar: DayCalendar
    let unit: VolumeUnit
    let allowedRange: ClosedRange<Date>
    let onAdd: (_ amountML: Int, _ timestamp: Date, _ preset: Preset?) -> Void

    @State private var amountText: String = ""
    @State private var selectedPreset: Preset?
    @State private var timestamp: Date
    @FocusState private var isAmountFocused: Bool

    init(
        day: HydrationDay,
        dayCalendar: DayCalendar,
        unit: VolumeUnit,
        allowedRange: ClosedRange<Date>,
        onAdd: @escaping (_ amountML: Int, _ timestamp: Date, _ preset: Preset?) -> Void
    ) {
        self.day = day
        self.dayCalendar = dayCalendar
        self.unit = unit
        self.allowedRange = allowedRange
        self.onAdd = onAdd

        let defaultTime: Date
        if day == dayCalendar.today() {
            defaultTime = min(max(Date.now, allowedRange.lowerBound), allowedRange.upperBound)
        } else {
            let noon = dayCalendar.calendar.date(
                from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
            ) ?? allowedRange.lowerBound
            defaultTime = min(max(noon, allowedRange.lowerBound), allowedRange.upperBound)
        }
        _timestamp = State(initialValue: defaultTime)
    }

    private var trimmedInput: String {
        amountText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validationResult: HydrationValidation.ValidationResult {
        HydrationValidation.validateDrinkAmount(amountText, unit: unit)
    }

    private var errorMessage: String? {
        guard !trimmedInput.isEmpty else { return nil }
        return validationResult.errorMessage(unit: unit)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !presets.isEmpty {
                    Section("Presets") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(presets) { preset in
                                    let isSelected = selectedPreset?.id == preset.id
                                    Button {
                                        selectedPreset = preset
                                        amountText = HydrationValidation.editableString(
                                            forMilliliters: preset.amountML,
                                            unit: unit
                                        )
                                    } label: {
                                        Label(
                                            "\(preset.name) · \(unit.format(milliliters: preset.amountML))",
                                            systemImage: preset.symbolName
                                        )
                                        .font(.subheadline)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(isSelected ? accentColor : .secondary)
                                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    HStack {
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .focused($isAmountFocused)
                            .accessibilityLabel(String(localized: "Drink amount in \(unit.symbol)"))
                            .onChange(of: amountText) { _, newValue in
                                if let preset = selectedPreset {
                                    let presetString = HydrationValidation.editableString(
                                        forMilliliters: preset.amountML,
                                        unit: unit
                                    )
                                    if newValue.trimmingCharacters(in: .whitespacesAndNewlines) != presetString {
                                        selectedPreset = nil
                                    }
                                }
                            }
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
                    Text("Amount")
                } footer: {
                    Text("Enter an amount up to \(unit.format(milliliters: HydrationValidation.maxDrinkML)).")
                }

                Section("Time") {
                    DatePicker(
                        "Time",
                        selection: $timestamp,
                        in: allowedRange,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add Drink")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        addDrink()
                    }
                    .disabled(resolvedAmountML == nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isAmountFocused = false
                    }
                }
            }
        }
        .applyNativeSheetChrome()
    }

    private var resolvedAmountML: Int? {
        if let preset = selectedPreset {
            let presetText = HydrationValidation.editableString(forMilliliters: preset.amountML, unit: unit)
            if trimmedInput == presetText {
                return preset.amountML
            }
        }
        return validationResult.milliliters
    }

    private func addDrink() {
        guard let amountML = resolvedAmountML else { return }
        let clampedTime = min(max(timestamp, allowedRange.lowerBound), allowedRange.upperBound)
        onAdd(amountML, clampedTime, selectedPreset)
        dismiss()
    }
}
