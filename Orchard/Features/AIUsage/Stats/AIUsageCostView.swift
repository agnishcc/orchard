import SwiftUI

struct AIUsageCostView: View {
    var body: some View {
        AIUsageStatsPage(tab: .aiUsageCost) { stats in
            let summary = stats.summary
            Section {
                AIUsageHeadline(title: String(localized: "Estimated Cost"), stats: stats, measure: .cost)
            } footer: {
                Text("What this usage would cost at API prices, not what your plans cost. Models without a known price aren't counted.")
            }
            AIUsageTimeSection(stats: stats, measure: .cost)
            AIUsageBreakdownSection(
                title: String(localized: "By Provider"), shares: summary.providers, measure: .cost,
                whole: summary.totals, showsProviders: true
            )
            AIUsageBreakdownSection(
                title: String(localized: "By Model"), shares: summary.models, measure: .cost, whole: summary.totals
            )
            AIUsageBreakdownSection(
                title: String(localized: "By Tool"), shares: summary.tools, measure: .cost,
                whole: summary.totals, parts: summary.profiles(of:)
            )
            AIUsageBreakdownSection(
                title: String(localized: "By Machine"), shares: summary.machines, measure: .cost, whole: summary.totals
            )
            Section {
                ForEach(stats.sessions) { session in
                    AIUsageSessionRow(session: session)
                }
            } header: {
                Text("Most Expensive Sessions")
            } footer: {
                Text("Only what each session used in this period.")
            }
        }
    }
}

private struct AIUsageSessionRow: View {
    let session: AIUsageSession

    private var detail: String {
        var parts = [session.machineId]
        if session.displayTitle != session.toolName {
            parts.insert(session.toolName, at: 0)
        }
        if let date = session.lastActiveDate {
            parts.append(date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.displayTitle)
                    .lineLimit(2)
                Text(session.models.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(AIUsageMeasure.cost.text(session.totals))
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}
