import Charts
import SwiftUI

struct EmilyStatsView: View {
    @Environment(EmilyStore.self) private var store
    @Environment(\.appAccentColor) private var accentColor

    @State private var span = 12
    @State private var selectedPeriod: String?

    var body: some View {
        NavigationStack {
            EmilyConnectedContent {
                if !store.allows(.statsRead) {
                    EmilyMissingScopeView(scope: .statsRead)
                } else if let stats = store.stats {
                    list(stats)
                } else if let message = store.errorMessage {
                    ContentUnavailableView {
                        Label("Stats Unavailable", systemImage: "chart.bar")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") {
                            Task { await store.refresh() }
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(AppTab.emilyStats.title)
            .appSwitcherToolbar()
        }
    }

    private func list(_ stats: EmilyStats) -> some View {
        List {
            if let message = store.errorMessage {
                Section {
                    EmilyNotice(message: message) {
                        Task { await store.refresh() }
                    }
                }
            }
            horizonSection(stats.summary)
            cashflowSection(stats)
            splitSection(stats.summary.split)
            if !stats.byAccount.isEmpty {
                Section("By Account") {
                    ForEach(stats.byAccount) { account in
                        breakdownRow(
                            name: account.last4.map { "\(account.name) •• \($0)" } ?? account.name,
                            color: nil,
                            active: account.activeEmiCount,
                            monthly: account.monthlyActivePaise,
                            remaining: account.remainingPaise,
                            whole: stats.summary.totals.totalRemainingPaise
                        )
                    }
                }
            }
            if !stats.byTag.isEmpty {
                Section {
                    ForEach(stats.byTag) { tag in
                        breakdownRow(
                            name: tag.name,
                            color: EmilyColors.tag(tag.color),
                            active: tag.activeEmiCount,
                            monthly: tag.monthlyActivePaise,
                            remaining: tag.remainingPaise,
                            whole: stats.summary.totals.totalRemainingPaise
                        )
                    }
                } header: {
                    Text("By Tag")
                } footer: {
                    Text("An EMI with several tags counts under each one.")
                }
            }
            totalsSection(stats.summary.totals)
        }
        .refreshable { await store.refresh() }
    }

    // MARK: - Debt-free date

    private func horizonSection(_ summary: EmilyStats.Summary) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Debt-Free")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if summary.totals.totalRemainingPaise == 0 {
                    Text("Nothing left to pay")
                        .font(.title2.weight(.bold))
                } else {
                    Text(summary.horizon.debtFreeDate.map(EmilyDay.label) ?? "–")
                        .font(.title2.weight(.bold))
                    Text("\(summary.horizon.monthsUntilDebtFree) months to go · \(EmilyMoney.format(summary.totals.totalRemainingPaise)) left")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Cashflow

    /// From the server's current month, or the last months if everything is in the past.
    private func shownMonths(_ stats: EmilyStats) -> [EmilyStats.Month] {
        guard let now = EmilyMonth(day: stats.summary.asOf) else { return Array(stats.monthlySchedule.prefix(span)) }
        let ahead = stats.monthlySchedule.filter { $0.period >= now }
        return ahead.isEmpty ? Array(stats.monthlySchedule.suffix(span)) : Array(ahead.prefix(span))
    }

    @ViewBuilder
    private func cashflowSection(_ stats: EmilyStats) -> some View {
        let months = shownMonths(stats)
        if !months.isEmpty {
            Section {
                Picker("Months Shown", selection: $span) {
                    ForEach([12, 24, 36, 60], id: \.self) { count in
                        Text("\(count / 12)Y").tag(count)
                    }
                }
                .pickerStyle(.segmented)

                if let month = months.first(where: { $0.period.rawValue == selectedPeriod }) ?? months.first {
                    HStack(alignment: .firstTextBaseline) {
                        Text(month.period.fullLabel)
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text("\(EmilyMoney.format(month.paidPaise)) paid · \(EmilyMoney.format(month.duePaise)) due")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                chart(months)
            } header: {
                Text("Cashflow")
            }
        }
    }

    private func chart(_ months: [EmilyStats.Month]) -> some View {
        Chart(months) { month in
            // Whole rupees are only for the height of a bar.
            BarMark(
                x: .value("Month", month.period.rawValue),
                y: .value("Amount", Int(month.paidPaise / 100))
            )
            .foregroundStyle(by: .value("Status", String(localized: "Paid")))
            .accessibilityLabel(month.period.fullLabel)
            .accessibilityValue("\(EmilyMoney.format(month.paidPaise)) paid")

            BarMark(
                x: .value("Month", month.period.rawValue),
                y: .value("Amount", Int(month.duePaise / 100))
            )
            .foregroundStyle(by: .value("Status", String(localized: "Due")))
            .accessibilityLabel(month.period.fullLabel)
            .accessibilityValue("\(EmilyMoney.format(month.duePaise)) due")
        }
        .chartForegroundStyleScale([
            String(localized: "Paid"): accentColor,
            String(localized: "Due"): accentColor.opacity(0.35),
        ])
        .chartXSelection(value: $selectedPeriod)
        .chartXAxis {
            AxisMarks(values: axisPeriods(months)) { value in
                AxisValueLabel {
                    if let period = value.as(String.self).flatMap(EmilyMonth.init(rawValue:)) {
                        Text(period.compactLabel)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let rupees = value.as(Int.self) {
                        Text(EmilyMoney.compact(Int64(rupees) * 100))
                    }
                }
            }
        }
        .frame(height: 220)
        .padding(.vertical, 8)
    }

    /// About four labels, however many months are shown.
    private func axisPeriods(_ months: [EmilyStats.Month]) -> [String] {
        let step = max(1, (months.count + 3) / 4)
        return stride(from: 0, to: months.count, by: step).map { months[$0].period.rawValue }
    }

    // MARK: - Breakdown

    private func splitSection(_ split: EmilyStats.Split) -> some View {
        Section("Yours and Others'") {
            EmilyBar(
                fraction: EmilyBar.share(split.selfRemainingPaise, of: split.selfRemainingPaise + split.otherRemainingPaise),
                color: accentColor,
                secondFraction: EmilyBar.share(split.otherRemainingPaise, of: split.selfRemainingPaise + split.otherRemainingPaise)
            )
            splitRow("Yours", color: accentColor, monthly: split.selfMonthlyPaise, remaining: split.selfRemainingPaise)
            splitRow("For others", color: EmilyColors.other, monthly: split.otherMonthlyPaise, remaining: split.otherRemainingPaise)
        }
    }

    private func splitRow(_ title: LocalizedStringKey, color: Color, monthly: Int64, remaining: Int64) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(title)
            Spacer(minLength: 8)
            amounts(monthly: monthly, remaining: remaining)
        }
        .accessibilityElement(children: .combine)
    }

    private func amounts(monthly: Int64, remaining: Int64) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(EmilyMoney.format(remaining)) left")
                .font(.subheadline.weight(.semibold))
            Text("\(EmilyMoney.format(monthly)) a month")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .monospacedDigit()
    }

    private func breakdownRow(
        name: String, color: Color?, active: Int, monthly: Int64, remaining: Int64, whole: Int64
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                    Text("\(active) active")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                amounts(monthly: monthly, remaining: remaining)
            }
            EmilyBar(fraction: EmilyBar.share(remaining, of: whole), color: color ?? accentColor)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func totalsSection(_ totals: EmilyStats.Totals) -> some View {
        Section("Totals") {
            LabeledContent("EMIs", value: "\(totals.totalEmis)")
            LabeledContent("Active", value: "\(totals.activeEmis)")
            LabeledContent("Upcoming", value: "\(totals.upcomingEmis)")
            LabeledContent("Done", value: "\(totals.doneEmis)")
            if totals.overdueEmis > 0 {
                LabeledContent("Overdue", value: EmilyMoney.format(totals.overduePaise))
            }
            LabeledContent("Scheduled", value: EmilyMoney.format(totals.totalScheduledPaise))
            LabeledContent("Paid", value: EmilyMoney.format(totals.totalPaidPaise))
            LabeledContent("Remaining", value: EmilyMoney.format(totals.totalRemainingPaise))
            LabeledContent("Interest", value: EmilyMoney.format(totals.totalInterestPaise))
            LabeledContent("Processing Fees", value: EmilyMoney.format(totals.totalProcessingFeePaise))
        }
    }
}
