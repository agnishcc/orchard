import SwiftUI
import UIKit

struct EmilyEMIsView: View {
    @Environment(EmilySettings.self) private var settings
    @Environment(EmilyStore.self) private var store
    @Environment(\.appAccentColor) private var accentColor

    @State private var showingForm = false
    @State private var showingFilters = false
    @State private var showingBulk = false
    @State private var archiveCandidate: EmilyEMI?
    @State private var actionError: String?

    var body: some View {
        @Bindable var store = store

        NavigationStack {
            EmilyConnectedContent {
                list
                    .searchable(text: $store.filter.query, prompt: "Name, merchant, person or tag")
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(AppTab.emilyEMIs.title)
            .navigationDestination(for: String.self) { id in
                EmilyEMIDetailView(emiID: id)
            }
            .appSwitcherToolbar()
            .toolbar {
                if settings.connection != nil {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            showingFilters = true
                        } label: {
                            Image(systemName: store.filter.hasExtraFilters
                                ? "line.3.horizontal.decrease.circle.fill"
                                : "line.3.horizontal.decrease.circle")
                        }
                        .accessibilityLabel("Filter and Sort")

                        if store.allows(.emisWrite) {
                            Button {
                                showingForm = true
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel("Add EMI")
                        }
                    }
                }
            }
            .sheet(isPresented: $showingForm) {
                EmilyEMIFormSheet(editing: nil, startMonth: EmilyMonth(day: store.today))
            }
            .sheet(isPresented: $showingFilters) {
                EmilyFilterSheet()
            }
            .sheet(isPresented: $showingBulk) {
                EmilyBulkPaySheet()
            }
            .confirmationDialog(
                "Archive \(archiveCandidate?.name ?? "")?",
                isPresented: Binding(
                    get: { archiveCandidate != nil },
                    set: { if !$0 { archiveCandidate = nil } }
                ),
                titleVisibility: .visible,
                presenting: archiveCandidate
            ) { emi in
                Button("Archive", role: .destructive) {
                    perform { try await store.setEMIArchived(id: emi.id, true) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("It no longer counts towards your totals. You can restore it from the Archived filter.")
            }
            .emilyErrorAlert($actionError)
        }
    }

    private var list: some View {
        List {
            if let message = store.errorMessage {
                Section {
                    EmilyNotice(message: message) {
                        Task { await store.refresh() }
                    }
                }
            }

            Section {
                if let summary = store.stats?.summary {
                    summaryCard(summary)
                        .emilyPlainRow()
                }
                statusChips
                    .emilyPlainRow()
            }

            if store.dueThisMonth.count > 1, store.allows(.paymentsWrite) {
                Section {
                    Button {
                        showingBulk = true
                    } label: {
                        Label("Mark Several Paid", systemImage: "checklist")
                            .badge(store.dueThisMonth.count)
                    }
                }
            }

            let visible = store.visibleEMIs
            if visible.isEmpty {
                Section {
                    emptyState
                        .emilyPlainRow()
                }
            } else {
                Section {
                    ForEach(visible) { emi in
                        row(emi)
                    }
                } header: {
                    Text("\(store.filter.status.title) · \(visible.count)")
                }
            }
        }
        .refreshable { await store.refresh() }
    }

    // MARK: - Summary

    private func summaryCard(_ summary: EmilyStats.Summary) -> some View {
        let monthly = summary.totals.monthlyActivePaise
        let split = summary.split
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(EmilyMonth(day: summary.asOf)?.fullLabel ?? summary.asOf)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(summary.totals.activeEmis) active")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accentColor)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(EmilyMoney.format(monthly))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(summaryDetail(summary))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if monthly > 0 {
                EmilyBar(
                    fraction: EmilyBar.share(split.selfMonthlyPaise, of: monthly),
                    color: accentColor,
                    secondFraction: EmilyBar.share(split.otherMonthlyPaise, of: monthly)
                )
            }
            if summary.totals.overduePaise > 0 {
                Label(
                    "\(EmilyMoney.format(summary.totals.overduePaise)) overdue",
                    systemImage: "exclamationmark.circle.fill"
                )
                .font(.footnote.weight(.semibold))
                .foregroundStyle(EmilyColors.overdue)
            }
        }
        .padding(18)
        .liquidGlassRounded(tint: accentColor.opacity(0.10))
        .accessibilityElement(children: .combine)
    }

    private func summaryDetail(_ summary: EmilyStats.Summary) -> String {
        if summary.totals.monthlyActivePaise == 0 {
            return String(localized: "No EMIs running this month")
        }
        guard summary.split.otherMonthlyPaise > 0 else {
            return String(localized: "a month, all yours")
        }
        let mine = EmilyMoney.format(summary.split.selfMonthlyPaise)
        let others = EmilyMoney.format(summary.split.otherMonthlyPaise)
        return String(localized: "\(mine) yours · \(others) for others")
    }

    private var statusChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LiquidGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(EmilyStatusFilter.allCases) { status in
                        let isSelected = store.filter.status == status
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            store.filter.status = status
                        } label: {
                            Text(status.title)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? accentColor : Color.primary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .liquidGlassCapsule(
                                    interactive: true,
                                    tint: isSelected ? accentColor.opacity(0.28) : nil
                                )
                        }
                        .buttonStyle(LiquidGlassPressStyle())
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(2)
            }
        }
    }

    // MARK: - Rows

    private func row(_ emi: EmilyEMI) -> some View {
        NavigationLink(value: emi.id) {
            EmilyEMIRow(emi: emi)
        }
        .disabled(store.isBusy(emi.id))
        .swipeActions(edge: .leading) {
            if let next = emi.nextDue, !emi.isArchived, store.allows(.paymentsWrite) {
                Button {
                    perform { try await store.markPaid(emiID: emi.id, period: next.period) }
                } label: {
                    Label("Mark \(next.period.compactLabel) Paid", systemImage: "checkmark")
                }
                .tint(accentColor)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if store.allows(.emisArchive) {
                if emi.isArchived {
                    Button("Restore") {
                        perform { try await store.setEMIArchived(id: emi.id, false) }
                    }
                } else {
                    Button("Archive") { archiveCandidate = emi }
                        .tint(.orange)
                }
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            if store.isRefreshing {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            }
        } else if store.emis.isEmpty {
            ContentUnavailableView(
                "No EMIs Yet",
                systemImage: MiniApp.emily.systemImage,
                description: Text("Tap + to add your first one.")
            )
        } else if store.filter.hasExtraFilters || !store.filter.query.isEmpty {
            ContentUnavailableView {
                Label("No Matches", systemImage: "magnifyingglass")
            } description: {
                Text("No EMI under \(store.filter.status.title) matches your search and filters.")
            } actions: {
                Button("Clear Search and Filters") {
                    let status = store.filter.status
                    let sort = store.filter.sort
                    store.filter = EmilyFilter(status: status, sort: sort)
                }
            }
        } else {
            ContentUnavailableView(
                "Nothing Here",
                systemImage: "tray",
                description: Text("No EMIs under \(store.filter.status.title).")
            )
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }
}

struct EmilyEMIRow: View {
    @Environment(\.appAccentColor) private var accentColor

    let emi: EmilyEMI

    private var color: Color { emi.isForOther ? EmilyColors.other : accentColor }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(emi.name)
                    .font(.body.weight(.semibold))
                Spacer(minLength: 8)
                Text(EmilyMoney.format(emi.amountPaise))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
            }
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
            EmilyBar(fraction: emi.progress, color: color)
            HStack {
                Text(dueText)
                    .foregroundStyle(emi.overdueCount > 0 ? EmilyColors.overdue : Color.secondary)
                Spacer(minLength: 8)
                Text("\(emi.paidMonths) of \(emi.durationMonths) paid")
                    .foregroundStyle(.secondary)
            }
            .font(.caption.weight(.medium))
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts = [emi.merchant]
        if let account = emi.accountLabel { parts.append(account) }
        if emi.isForOther, let person = emi.beneficiaryName {
            parts.append(String(localized: "for \(person)"))
        }
        return parts.joined(separator: " · ")
    }

    private var dueText: String {
        guard let next = emi.nextDue else {
            return emi.foreclosed ? String(localized: "Foreclosed") : String(localized: "Paid off")
        }
        if emi.overdueCount > 0 {
            return String(localized: "\(EmilyMoney.format(emi.overduePaise)) overdue")
        }
        if next.daysUntil == 0 { return String(localized: "Due today") }
        return String(localized: "Due \(EmilyDay.label(next.dueDate))")
    }
}

extension View {
    /// A list row without the list's own background, for cards that draw theirs.
    func emilyPlainRow() -> some View {
        listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
