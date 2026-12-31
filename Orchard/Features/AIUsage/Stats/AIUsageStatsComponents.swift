import Charts
import SwiftUI

/// Colours that tell providers apart. Each keeps its own whatever else is shown.
///
/// Neighbours in this order were checked to look different to colour-blind readers, in light and
/// dark. Check again before adding or moving one.
enum AIUsagePalette {
    private static let colors: [(provider: String, color: Color)] = [
        ("gemini", Color(light: 0x257DE0, dark: 0x338CED)),
        ("claude", Color(light: 0xF47230, dark: 0xE76624)),
        ("codex", Color(light: 0x00B894, dark: 0x00A888)),
        ("minimax", Color(light: 0xF2A600, dark: 0xD28E05)),
        ("opencode-go", Color(light: 0x6A4CE2, dark: 0x9887EF)),
        ("github-copilot", Color(light: 0xEC4647, dark: 0xEB6263)),
    ]

    static let order = colors.map { $0.provider }

    /// Grey for a provider without a colour. It is still named in the list below the chart.
    static func color(_ provider: String) -> Color {
        colors.first { $0.provider == provider }?.color ?? .gray
    }
}

/// The period picker, then the chosen period's stats or why there are none.
struct AIUsageStatsPage<Content: View>: View {
    /// What to load. Coming back to the app loads again.
    private struct Request: Equatable {
        let period: AIUsagePeriod
        let isActive: Bool
    }

    @Environment(AIUsageSettings.self) private var settings
    @Environment(AIUsageStatsStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var showingConnectionSheet = false

    let tab: AppTab
    @ViewBuilder let content: (AIUsageStats) -> Content

    var body: some View {
        NavigationStack {
            Group {
                if settings.connection == nil {
                    AIUsageNotConnectedView { showingConnectionSheet = true }
                } else {
                    list
                }
            }
            .navigationTitle(tab.title)
            .navigationBarTitleDisplayMode(.inline)
            .appSwitcherToolbar()
            .sheet(isPresented: $showingConnectionSheet) {
                AIUsageConnectionSheet()
            }
        }
    }

    private var list: some View {
        List {
            if let message = store.errorMessage {
                Section {
                    EmilyNotice(message: message) {
                        Task { await store.load() }
                    }
                }
            }
            if let stats = store.stats {
                if stats.summary.totals.totalTokens == 0 {
                    Text("No usage in this period.")
                        .foregroundStyle(.secondary)
                } else {
                    content(stats)
                }
            } else if store.errorMessage == nil {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .pinnedToTop { periodPicker }
        .refreshable { await store.load() }
        .task(id: Request(period: store.period, isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            await store.loadIfStale()
        }
    }

    private var periodPicker: some View {
        @Bindable var store = store
        return Picker("Period", selection: $store.period) {
            ForEach(AIUsagePeriod.allCases) { period in
                Text(period.title).tag(period)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }
}

private extension View {
    /// Keeps a bar under the title while the rest scrolls beneath both.
    @ViewBuilder
    func pinnedToTop(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .top, spacing: 0) { bar() }
        } else {
            safeAreaInset(edge: .top, spacing: 0) { bar().background(.bar) }
        }
    }
}

/// The period's total, and how it compares with the one before.
struct AIUsageHeadline: View {
    let title: String
    let stats: AIUsageStats
    let measure: AIUsageMeasure

    private var comparison: String? {
        let before = measure.value(stats.previous)
        guard let change = AIUsageAmount.change(from: before, to: measure.value(stats.summary.totals)) else { return nil }
        return String(localized: "\(change) from \(stats.period.before(measure.text(before)))")
    }

    /// Only once there is more than a day to average.
    private var average: String? {
        guard stats.days > 1 else { return nil }
        let daily = measure.text(measure.value(stats.summary.totals) / stats.days)
        return String(localized: "About \(daily) a day")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(measure.text(stats.summary.totals))
                .font(.largeTitle.weight(.bold))
            if let comparison {
                Text(comparison)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let average {
                Text(average)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// A bar for each hour, day or week, split by provider.
struct AIUsageTimeSection: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let stats: AIUsageStats
    let measure: AIUsageMeasure

    @State private var selectedKey: String?

    var body: some View {
        let bars = stats.bars(measure, order: AIUsagePalette.order)
        Section("Over Time") {
            if let slot = stats.slots.first(where: { key($0.start) == selectedKey }) ?? stats.slots.last {
                detail(slot, bars: bars.filter { $0.slot == slot.start })
            }
            chart(bars)
        }
    }

    private func detail(_ slot: DateInterval, bars: [AIUsageBar]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(fullLabel(slot))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(measure.text(bars.map(\.value).reduce(0, +)))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            Text(bars.isEmpty
                ? String(localized: "Nothing used")
                : bars.map { "\(name($0.series)) \(measure.text($0.value))" }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                // Room for two lines, so the chart doesn't move as the selection does.
                .lineLimit(hasLargeText ? 8 : 2, reservesSpace: !hasLargeText)
        }
        .accessibilityElement(children: .combine)
    }

    private func chart(_ bars: [AIUsageBar]) -> some View {
        let series = (AIUsagePalette.order + [AIUsageBar.other]).filter { id in
            bars.contains { $0.series == id }
        }
        let labelled = labelledKeys
        return Chart(bars) { bar in
            BarMark(
                x: .value("Time", key(bar.slot)),
                y: .value("Amount", bar.value),
                width: .ratio(0.7)
            )
            .foregroundStyle(by: .value("Provider", name(bar.series)))
            .accessibilityLabel("\(barLabel(bar)), \(name(bar.series))")
            .accessibilityValue(measure.text(bar.value))
        }
        .chartXScale(domain: stats.slots.map { key($0.start) })
        .chartForegroundStyleScale(domain: series.map(name), range: series.map(AIUsagePalette.color))
        .chartXSelection(value: $selectedKey)
        .chartXAxis {
            // Passing the values to label doesn't work here: every bar gets a label anyway.
            AxisMarks { value in
                if let key = value.as(String.self), labelled.contains(key),
                   let slot = stats.slots.first(where: { self.key($0.start) == key }) {
                    AxisValueLabel { Text(shortLabel(slot)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(measure.axisText(amount))
                    }
                }
            }
        }
        // The legend takes its space from the bars.
        .frame(height: hasLargeText ? 400 : 220)
        .padding(.vertical, 8)
    }

    // MARK: - Labels

    private var hasLargeText: Bool { dynamicTypeSize.isAccessibilitySize }

    private func key(_ start: Date) -> String {
        String(Int(start.timeIntervalSince1970))
    }

    /// The bars with a label under them: all seven of a week, or about four. Fewer in large text.
    private var labelledKeys: Set<String> {
        let count = stats.slots.count
        let most = hasLargeText ? 3 : count <= 7 ? 7 : 4
        let step = max(1, (count + most - 1) / most)
        return Set(stride(from: 0, to: count, by: step).map { key(stats.slots[$0].start) })
    }

    private func name(_ series: String) -> String {
        AIUsageName.provider(series)
    }

    private func barLabel(_ bar: AIUsageBar) -> String {
        stats.slots.first { $0.start == bar.slot }.map(fullLabel) ?? ""
    }

    private func shortLabel(_ slot: DateInterval) -> String {
        switch stats.period {
        case .day: slot.start.formatted(.dateTime.hour().minute())
        case .week: slot.start.formatted(.dateTime.weekday(.abbreviated))
        case .month, .quarter: slot.start.formatted(.dateTime.day().month(.abbreviated))
        }
    }

    private func fullLabel(_ slot: DateInterval) -> String {
        switch stats.period {
        case .day:
            return slot.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        case .week, .month:
            return slot.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        case .quarter:
            // The end is the first moment of the next week.
            let last = max(slot.end.addingTimeInterval(-1), slot.start)
            return (slot.start..<last).formatted(.interval.day().month(.abbreviated))
        }
    }
}

/// Bars for each part of the total, biggest first.
struct AIUsageBreakdownSection: View {
    let title: String
    let shares: [AIUsageShare]
    let measure: AIUsageMeasure
    let whole: AIUsageTotals
    var showsProviders = false
    /// The parts a row opens, if it has any.
    var parts: (String) -> [AIUsageShare] = { _ in [] }

    var body: some View {
        let sorted = AIUsageShare.sorted(shares, by: measure)
        let shown = sorted.count > 6 ? Array(sorted.prefix(5)) : sorted
        let hidden = sorted.dropFirst(shown.count)
        Section(title) {
            ForEach(shown) { share in
                let inner = parts(share.id)
                if inner.isEmpty {
                    row(share)
                } else {
                    NavigationLink {
                        AIUsageBreakdownList(title: share.name, shares: inner, measure: measure, whole: share.totals)
                    } label: {
                        row(share)
                    }
                }
            }
            if !hidden.isEmpty {
                NavigationLink {
                    AIUsageBreakdownList(
                        title: title, shares: sorted, measure: measure, whole: whole, showsProviders: showsProviders
                    )
                } label: {
                    LabeledContent(
                        String(localized: "\(hidden.count) more"),
                        value: measure.text(hidden.map { measure.value($0.totals) }.reduce(0, +))
                    )
                    .monospacedDigit()
                }
            }
        }
    }

    private func row(_ share: AIUsageShare) -> some View {
        AIUsageBreakdownRow(share: share, measure: measure, whole: whole, showsProvider: showsProviders)
    }
}

/// Every part of the total, on its own page.
struct AIUsageBreakdownList: View {
    let title: String
    let shares: [AIUsageShare]
    let measure: AIUsageMeasure
    let whole: AIUsageTotals
    var showsProviders = false

    var body: some View {
        List(AIUsageShare.sorted(shares, by: measure)) { share in
            AIUsageBreakdownRow(share: share, measure: measure, whole: whole, showsProvider: showsProviders)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AIUsageBreakdownRow: View {
    @Environment(\.appAccentColor) private var accentColor

    let share: AIUsageShare
    let measure: AIUsageMeasure
    let whole: AIUsageTotals
    /// Adds the provider's icon, and draws the bar in its colour from the chart.
    let showsProvider: Bool

    private var fraction: Double {
        let total = measure.value(whole)
        return total > 0 ? measure.value(share.totals) / total : 0
    }

    private var detail: String {
        let percent = AIUsagePercent.text(fraction * 100)
        switch measure {
        case .cost:
            guard let rate = share.totals.costPerMillionTokens else {
                return String(localized: "\(AIUsageAmount.count(share.totals.totalTokens)) tokens")
            }
            return String(localized: "\(percent) · \(AIUsageAmount.dollars(rate)) per 1M tokens")
        case .tokens:
            let turns = AIUsageAmount.count(share.totals.turns)
            let sessions = AIUsageAmount.count(share.totals.sessions)
            return String(localized: "\(percent) · Turns: \(turns) · Sessions: \(sessions)")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        if showsProvider {
                            AIUsageProviderIconView(providerID: share.id, size: 18)
                        }
                        Text(share.name)
                    }
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(measure.text(share.totals))
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            EmilyBar(fraction: fraction, color: showsProvider ? AIUsagePalette.color(share.id) : accentColor)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
