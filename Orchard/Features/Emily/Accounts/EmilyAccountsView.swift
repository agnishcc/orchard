import SwiftUI

struct EmilyAccountsView: View {
    private struct FormRequest: Identifiable {
        let account: EmilyAccount?
        var id: String { account?.id ?? "" }
    }

    @Environment(EmilySettings.self) private var settings
    @Environment(EmilyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.appAccentColor) private var accentColor

    @State private var formRequest: FormRequest?
    @State private var archiveCandidate: EmilyAccount?
    @State private var actionError: String?

    private var current: [EmilyAccount] { store.accounts.filter { !$0.isArchived } }
    private var archived: [EmilyAccount] { store.accounts.filter(\.isArchived) }

    var body: some View {
        NavigationStack {
            EmilyConnectedContent {
                if store.allows(.accountsRead) {
                    list
                } else {
                    EmilyMissingScopeView(scope: .accountsRead)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(AppTab.emilyAccounts.title)
            .appSwitcherToolbar()
            .toolbar {
                if settings.connection != nil, store.allows(.accountsWrite) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            formRequest = FormRequest(account: nil)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add Account")
                    }
                }
            }
            .sheet(item: $formRequest) { request in
                EmilyAccountFormSheet(editing: request.account)
            }
            .confirmationDialog(
                "Archive \(archiveCandidate?.name ?? "")?",
                isPresented: Binding(
                    get: { archiveCandidate != nil },
                    set: { if !$0 { archiveCandidate = nil } }
                ),
                titleVisibility: .visible,
                presenting: archiveCandidate
            ) { account in
                Button("Archive", role: .destructive) { setArchived(account, true) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("EMIs already on it stay linked. You can restore it at any time.")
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
            if !current.isEmpty {
                Section {
                    ForEach(current) { row($0) }
                } footer: {
                    if store.allows(.accountsWrite) {
                        Text("Swipe an account to edit or archive it. Tap it to see its EMIs.")
                    }
                }
            }
            if !archived.isEmpty {
                Section("Archived") {
                    ForEach(archived) { row($0) }
                }
            }
        }
        .refreshable { await store.refresh() }
        .overlay {
            if store.accounts.isEmpty, store.errorMessage == nil {
                if store.hasLoaded {
                    ContentUnavailableView(
                        "No Accounts Yet",
                        systemImage: "creditcard",
                        description: Text("Add the cards and loans your EMIs are on.")
                    )
                } else {
                    ProgressView()
                }
            }
        }
    }

    private func row(_ account: EmilyAccount) -> some View {
        Button {
            store.filter = EmilyFilter(status: .all, accountID: account.id)
            router.select(.emilyEMIs)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: account.kind.systemImage)
                        .foregroundStyle(accentColor)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.label)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.primary)
                        Text("\(account.issuer) · \(account.kind.title)")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(EmilyMoney.format(account.remainingPaise))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.primary)
                        Text("left to pay")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                }
                if let limit = account.creditLimitPaise, let used = account.utilization {
                    EmilyBar(fraction: used, color: utilizationColor(used))
                    Text("\(used.formatted(.percent.precision(.fractionLength(0)))) of \(EmilyMoney.format(limit)) limit")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                Text(activity(account))
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .disabled(store.isBusy(account.id))
        .accessibilityHint("Shows its EMIs")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if store.allows(.accountsWrite) {
                if account.isArchived {
                    Button("Restore") { setArchived(account, false) }
                } else {
                    Button("Archive") { archiveCandidate = account }
                        .tint(.orange)
                    Button("Edit") { formRequest = FormRequest(account: account) }
                        .tint(accentColor)
                }
            }
        }
    }

    private func activity(_ account: EmilyAccount) -> String {
        guard account.activeEmiCount > 0 else { return String(localized: "No active EMIs") }
        let monthly = EmilyMoney.format(account.monthlyActivePaise)
        return String(localized: "\(account.activeEmiCount) active · \(monthly) a month")
    }

    private func utilizationColor(_ used: Double) -> Color {
        if used >= 0.75 { return EmilyColors.overdue }
        return used >= 0.4 ? EmilyColors.partial : accentColor
    }

    private func setArchived(_ account: EmilyAccount, _ archived: Bool) {
        Task {
            do {
                try await store.setAccountArchived(id: account.id, archived)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }
}
