import Charts
import SwiftUI

struct AIUsageHistoryView: View {
    /// What the chart shows. A change loads it again.
    private struct Request: Equatable {
        let provider: String?
        let range: AIUsageRange
        let updatedAt: String?
        let attempt: Int
    }

    @Environment(AIUsageSettings.self) private var settings
    @Environment(AIUsageStore.self) private var store
    @Environment(AIUsageIconStore.self) private var icons
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.colorScheme) private var colorScheme

    @State private var chosenProvider: String?
    @State private var range: AIUsageRange = .day
    @State private var series: [AIUsageSeries]?
    @State private var span: ClosedRange<Date>?
    @State private var errorMessage: String?
    @State private var attempt = 0
    @State private var showingConnectionSheet = false

    /// The chosen provider, or the first one with limits.
    private var providerID: String? {
        if let chosenProvider, store.providers.contains(where: { $0.id == chosenProvider }) {
            return chosenProvider
        }
        return (store.providers.first { !$0.windows.isEmpty } ?? store.providers.first)?.id
    }

    private var request: Request {
        Request(provider: providerID, range: range, updatedAt: store.report?.updatedAt, attempt: attempt)
    }

    var body: some View {
        NavigationStack {
            Group {
                if settings.connection == nil {
                    AIUsageNotConnectedView { showingConnectionSheet = true }
                } else {
                    list
                }
            }
            .navigationTitle("History")
            .appSwitcherToolbar()
            .sheet(isPresented: $showingConnectionSheet) {
                AIUsageConnectionSheet()
            }
            .task { await store.loadIfStale() }
            .task(id: request) { await load() }
            // Another provider's chart must not stay up under the new name.
            .onChange(of: providerID) { _, _ in series = nil }
            .onChange(of: range) { _, _ in series = nil }
        }
    }

    private var list: some View {
        List {
            Section {
                Picker(
                    selection: Binding(get: { providerID }, set: { chosenProvider = $0 })
                ) {
                    ForEach(store.providers) { provider in
                        Label {
                            Text(provider.name)
                        } icon: {
                            if let uiImage = AIUsageProviderMenuIcon.image(
                                providerID: provider.id,
                                style: settings.iconStyle,
                                customImage: icons.customImage(for: provider.id),
                                colorScheme: colorScheme
                            ) {
                                Image(uiImage: uiImage)
                            }
                        }
                        .tag(Optional(provider.id))
                    }
                } label: {
                    HStack(spacing: 8) {
                        if let providerID {
                            AIUsageProviderIconView(providerID: providerID, size: 20)
                        }
                        Text("Provider")
                    }
                }
                Picker("Range", selection: $range) {
                    ForEach(AIUsageRange.allCases) { range in
                        Text(range.title).tag(range)
                    }
                }
                .pickerStyle(.segmented)
            }

            if let message = errorMessage ?? (store.report == nil ? store.errorMessage : nil) {
                Section {
                    EmilyNotice(message: message) {
                        attempt += 1
                        Task { await store.load() }
                    }
                }
            } else if let series, let span {
                if series.isEmpty {
                    Text("No readings in this range.")
                        .foregroundStyle(.secondary)
                }
                ForEach(series) { item in
                    section(item, span: span)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .refreshable {
            await store.load()
            await load()
        }
    }

    private func section(_ item: AIUsageSeries, span: ClosedRange<Date>) -> some View {
        Section {
            Chart(item.samples) { sample in
                // Readings drop when a limit resets, so don't draw a slope between them.
                LineMark(
                    x: .value("Time", sample.date),
                    y: .value("Used", shown(sample.usedPercent))
                )
                .interpolationMethod(.stepEnd)
                .foregroundStyle(accentColor)
            }
            .chartYScale(domain: 0...100)
            .chartXScale(domain: span)
            .chartYAxis {
                AxisMarks(values: [0, 50, 100]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let percent = value.as(Int.self) {
                            Text(verbatim: "\(percent)%")
                        }
                    }
                }
            }
            .frame(height: 140)
            .padding(.vertical, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(item.label) history")
            .accessibilityValue(summary(item))
        } header: {
            Text(item.label)
        } footer: {
            Text(summary(item))
        }
    }

    private func shown(_ used: Double) -> Double {
        AIUsagePercent.shown(used: used, showsRemaining: settings.showsRemaining)
    }

    private func summary(_ item: AIUsageSeries) -> String {
        let latest = AIUsagePercent.text(shown(item.latest))
        let peak = AIUsagePercent.text(shown(item.peak))
        return settings.showsRemaining
            ? String(localized: "Now \(latest) left. Lowest was \(peak).")
            : String(localized: "Now \(latest) used. Highest was \(peak).")
    }

    private func load() async {
        guard let providerID else { return }
        let range = self.range
        let now = Date.now
        do {
            let loaded = try await store.series(provider: providerID, range: range, now: now)
            guard !Task.isCancelled else { return }
            series = loaded
            span = now.addingTimeInterval(-range.duration)...now
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}
