import SwiftData
import SwiftUI
import UIKit

struct TodayView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(HydrationService.self) private var hydrationService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.appAccentColor) private var accentColor

    @Query(
        filter: #Predicate<Preset> { $0.showOnToday },
        sort: \Preset.sortOrder
    )
    private var todayPresets: [Preset]

    @State private var viewModel: TodayViewModel
    @State private var showingCustomDrinkSheet = false
    @State private var editingEntry: DrinkEntry?
    @State private var errorMessage: String?

    init(hydrationService: HydrationService, settings: WatterySettings) {
        _viewModel = State(
            initialValue: TodayViewModel(
                hydrationService: hydrationService,
                settings: settings
            )
        )
    }

    var body: some View {
        NavigationStack {
            List {
                progressSection
                quickAddSection
                entriesSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Today")
            .appSwitcherToolbar()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingCustomDrinkSheet = true
                    } label: {
                        Label("Add Custom Drink", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingCustomDrinkSheet) {
                CustomDrinkSheet { amountML in
                    logDrink(amountML: amountML, preset: nil)
                }
            }
            .sheet(item: $editingEntry) { entry in
                EditEntrySheet(entry: entry, unit: settings.unit) { amountML, timestamp in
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
            .safeAreaInset(edge: .bottom) {
                undoBanner
            }
            .animation(reduceMotion ? .none : .snappy(duration: 0.25), value: viewModel.showUndoBanner)
            .onAppear {
                viewModel.refresh()
            }
            .onChange(of: hydrationService.changeRevision) { _, _ in
                viewModel.refresh()
            }
            .onChange(of: settings.dayStartHour) { _, _ in
                viewModel.refresh()
            }
            .onChange(of: settings.unit) { _, _ in
                viewModel.updateUndoMessageIfVisible()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    viewModel.refresh()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                viewModel.refresh()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                viewModel.refresh()
            }
            .task(id: viewModel.nextDayBoundary) {
                let interval = max(1, viewModel.nextDayBoundary.timeIntervalSinceNow)
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { return }
                viewModel.refresh()
            }
        }
    }

    private var progressSection: some View {
        Section {
            HydrationSummaryCard(
                totalML: viewModel.totalML,
                targetML: viewModel.targetML,
                percentage: viewModel.percentage,
                percentageInteger: viewModel.percentageInteger,
                remainingML: viewModel.remainingML,
                surplusML: viewModel.surplusML,
                unit: settings.unit
            )
            .listRowInsets(EdgeInsets(top: 6, leading: 2, bottom: 6, trailing: 2))
            .listRowBackground(Color.clear)
        }
    }

    private var quickAddColumns: [GridItem] {
        if dynamicTypeSize >= .xxLarge {
            return [GridItem(.flexible(), spacing: 10)]
        }
        return [GridItem(.adaptive(minimum: 150), spacing: 10)]
    }

    private var quickAddSection: some View {
        Section("Quick Add") {
            LiquidGlassContainer(spacing: 10) {
                LazyVGrid(columns: quickAddColumns, spacing: 10) {
                    ForEach(todayPresets) { preset in
                        let formattedAmount = settings.unit.format(milliliters: preset.amountML)
                        Button {
                            logDrink(amountML: preset.amountML, preset: preset)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: preset.symbolName)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(accentColor)
                                    .frame(width: 34, height: 34)
                                    .background(accentColor.opacity(0.14), in: Circle())
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(dynamicTypeSize >= .xxLarge ? nil : 2)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(formattedAmount)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, dynamicTypeSize >= .accessibility1 ? 20 : 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            .liquidGlassCapsule(interactive: true)
                        }
                        .buttonStyle(LiquidGlassPressStyle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(preset.name), \(formattedAmount)")
                        .accessibilityHint(String(localized: "Logs drink"))
                    }

                    Button {
                        showingCustomDrinkSheet = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(accentColor)
                                .frame(width: 34, height: 34)
                                .background(accentColor.opacity(0.18), in: Circle())
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Custom")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(dynamicTypeSize >= .xxLarge ? nil : 1)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("Any amount")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(dynamicTypeSize >= .xxLarge ? nil : 1)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, dynamicTypeSize >= .accessibility1 ? 20 : 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .liquidGlassCapsule(
                            interactive: true,
                            tint: accentColor.opacity(0.35)
                        )
                    }
                    .buttonStyle(LiquidGlassPressStyle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(localized: "Add custom drink"))
                    .accessibilityHint(String(localized: "Opens custom drink amount entry"))
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 2, bottom: 8, trailing: 2))
            .listRowBackground(Color.clear)
        }
    }

    private var entriesSection: some View {
        Section("Today's Drinks") {
            if viewModel.entries.isEmpty {
                ContentUnavailableView {
                    Label("No Drinks Logged", systemImage: "drop")
                } description: {
                    Text("Tap a preset or Custom above to log your first drink today.")
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } else {
                ForEach(viewModel.entries) { entry in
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

    @ViewBuilder
    private var undoBanner: some View {
        if viewModel.showUndoBanner, let undoMessage = viewModel.undoMessage {
            LiquidGlassContainer {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(accentColor)
                        .accessibilityHidden(true)
                    Text(undoMessage)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Undo") {
                        performUndo()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accentColor)
                    .accessibilityLabel(String(localized: "Undo \(undoMessage)"))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .liquidGlassCapsule(interactive: true)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityElement(children: .contain)
            }
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func logDrink(amountML: Int, preset: Preset?) {
        do {
            let outcome = try viewModel.log(amountML: amountML, preset: preset)
            if outcome.reachedGoalFirstTime {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }

            let formatted = settings.unit.format(milliliters: outcome.amountML)
            let announcement = outcome.reachedGoalFirstTime
                ? String(localized: "Logged \(formatted). Daily goal reached.")
                : String(localized: "Logged \(formatted).")
            AccessibilityNotification.Announcement(announcement).post()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateEntry(_ entry: DrinkEntry, amountML: Int, timestamp: Date) {
        do {
            try viewModel.update(entry: entry, amountML: amountML, timestamp: timestamp)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteEntries(at offsets: IndexSet) {
        for index in offsets {
            guard viewModel.entries.indices.contains(index) else { continue }
            do {
                try viewModel.delete(entry: viewModel.entries[index])
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func performUndo() {
        do {
            let removed = try viewModel.undoLast()
            if let removed {
                let formatted = settings.unit.format(milliliters: removed.amountML)
                AccessibilityNotification.Announcement(String(localized: "Removed \(formatted).")).post()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
