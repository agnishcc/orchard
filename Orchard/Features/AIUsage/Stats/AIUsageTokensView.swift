import SwiftUI

struct AIUsageTokensView: View {
    var body: some View {
        AIUsageStatsPage(tab: .aiUsageTokens) { stats in
            let summary = stats.summary
            Section {
                AIUsageHeadline(title: String(localized: "Tokens"), stats: stats, measure: .tokens)
                AIUsageCounts(totals: summary.totals)
            }
            AIUsageTimeSection(stats: stats, measure: .tokens)
            AIUsageTokenTypesSection(totals: summary.totals)
            AIUsageBreakdownSection(
                title: String(localized: "By Provider"), shares: summary.providers, measure: .tokens,
                whole: summary.totals, showsProviders: true
            )
            AIUsageBreakdownSection(
                title: String(localized: "By Model"), shares: summary.models, measure: .tokens, whole: summary.totals
            )
            AIUsageBreakdownSection(
                title: String(localized: "By Tool"), shares: summary.tools, measure: .tokens,
                whole: summary.totals, parts: summary.profiles(of:)
            )
            AIUsageBreakdownSection(
                title: String(localized: "By Machine"), shares: summary.machines, measure: .tokens, whole: summary.totals
            )
            // One day has each hour once, which the bars already show.
            if stats.period != .day {
                AIUsageBusyHoursSection(stats: stats)
            }
            AIUsageSyncSection(machines: stats.machines)
        }
    }
}

private struct AIUsageCounts: View {
    let totals: AIUsageTotals

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) { tiles }
            VStack(alignment: .leading, spacing: 12) { tiles }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var tiles: some View {
        tile("Turns", AIUsageAmount.count(totals.turns))
        tile("Sessions", AIUsageAmount.count(totals.sessions))
        tile("Cache Hits", AIUsagePercent.text(totals.cacheHitRate * 100))
    }

    private func tile(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title3.weight(.semibold))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Cached, new and written tokens, from the cheapest kind to the dearest.
private struct AIUsageTokenTypesSection: View {
    private struct Kind: Identifiable {
        let id: String
        let tokens: Int64
        let opacity: Double
    }

    @Environment(\.appAccentColor) private var accentColor

    let totals: AIUsageTotals

    private var kinds: [Kind] {
        [
            Kind(id: String(localized: "Read from Cache"), tokens: totals.cacheReadTokens, opacity: 0.3),
            Kind(id: String(localized: "Input"), tokens: totals.inputTokens, opacity: 0.5),
            Kind(id: String(localized: "Written to Cache"), tokens: totals.cacheWriteTokens, opacity: 0.75),
            Kind(id: String(localized: "Output"), tokens: totals.outputTokens, opacity: 1),
        ]
    }

    var body: some View {
        Section("Token Types") {
            bar
            ForEach(kinds) { kind in
                HStack(spacing: 8) {
                    Circle()
                        .fill(accentColor.opacity(kind.opacity))
                        .frame(width: 10, height: 10)
                        .accessibilityHidden(true)
                    Text(kind.id)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(AIUsageAmount.count(kind.tokens))
                            .fontWeight(.semibold)
                        Text(AIUsagePercent.text(share(kind) * 100))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var bar: some View {
        let shown = kinds.filter { $0.tokens > 0 }
        let gap = 2.0
        return GeometryReader { geometry in
            let width = max(geometry.size.width - gap * Double(max(shown.count - 1, 0)), 0)
            HStack(spacing: gap) {
                ForEach(shown) { kind in
                    accentColor.opacity(kind.opacity)
                        .frame(width: width * share(kind))
                }
            }
        }
        .frame(height: 12)
        .clipShape(Capsule())
        .padding(.vertical, 4)
        .accessibilityHidden(true)
    }

    private func share(_ kind: Kind) -> Double {
        totals.totalTokens > 0 ? Double(kind.tokens) / Double(totals.totalTokens) : 0
    }
}

/// Turns by weekday and hour, darkest at the busiest.
private struct AIUsageBusyHoursSection: View {
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.calendar) private var calendar

    let stats: AIUsageStats

    var body: some View {
        let hours = stats.busyHours(calendar: calendar)
        if let busiest = hours.max(by: { $0.turns < $1.turns }), busiest.turns > 0 {
            Section {
                grid(hours, most: busiest.turns)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Busiest times")
                    .accessibilityValue(summary(busiest))
            } header: {
                Text("Busiest Times")
            } footer: {
                Text(summary(busiest))
            }
        }
    }

    /// Plain stacks: Swift Charts puts the day names over the cells, and `Grid` makes it wider than the row.
    private func grid(_ hours: [AIUsageBusyHour], most: Int64) -> some View {
        let days = stride(from: 0, to: hours.count, by: 24).map { Array(hours[$0..<($0 + 24)]) }
        let cellHeight = 22.0
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(days, id: \.[0].weekday) { day in
                    Text(calendar.shortWeekdaySymbols[day[0].weekday - 1])
                        .fixedSize()
                        .frame(height: cellHeight)
                }
            }
            VStack(spacing: 2) {
                ForEach(days, id: \.[0].weekday) { day in
                    HStack(spacing: 2) {
                        ForEach(day) { hour in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(color(hour.turns, most: most))
                        }
                    }
                    .frame(height: cellHeight)
                }
                // Four equal parts, so each starts at the cell of its hour.
                HStack(spacing: 2) {
                    ForEach([0, 6, 12, 18], id: \.self) { hour in
                        Text(label(hour: hour))
                            .fixedSize()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        // Larger names would leave no room for the cells. The footer says the busiest time in full.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.vertical, 8)
    }

    private func color(_ turns: Int64, most: Int64) -> Color {
        turns == 0 ? .secondary.opacity(0.1) : accentColor.opacity(0.2 + 0.8 * Double(turns) / Double(most))
    }

    private func label(hour: Int) -> String {
        let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: stats.interval.end)
        return date?.formatted(.dateTime.hour()) ?? String(hour)
    }

    private func summary(_ busiest: AIUsageBusyHour) -> String {
        let day = calendar.weekdaySymbols[busiest.weekday - 1]
        let turns = AIUsageAmount.count(busiest.turns)
        return String(localized: "Busiest on \(day) around \(label(hour: busiest.hour)). Turns: \(turns).")
    }
}

private struct AIUsageSyncSection: View {
    let machines: [AIUsageMachine]

    var body: some View {
        if !machines.isEmpty {
            Section {
                ForEach(machines) { machine in
                    LabeledContent(machine.machineId) {
                        if let date = machine.lastSyncDate {
                            Text(date.formatted(.relative(presentation: .named)))
                        }
                    }
                    if let problem = machine.problem {
                        EmilyNotice(message: problem)
                    }
                }
            } header: {
                Text("Last Sync")
            } footer: {
                Text("Usage appears here after its machine syncs.")
            }
        }
    }
}
