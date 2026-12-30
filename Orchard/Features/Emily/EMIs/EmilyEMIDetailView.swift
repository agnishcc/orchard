import SwiftUI
import UIKit

struct EmilyEMIDetailView: View {
    @Environment(EmilyStore.self) private var store
    @Environment(\.appAccentColor) private var accentColor

    let emiID: String

    @State private var showingForm = false
    @State private var payMode: EmilyPaySheet.Mode?
    @State private var editedPayment: EmilyPayment?
    @State private var deletedPayment: EmilyPayment?
    @State private var undoneMonth: EmilyInstalment?
    @State private var confirmingArchive = false
    @State private var actionError: String?

    private var emi: EmilyEMI? { store.emi(id: emiID) }
    private var isBusy: Bool { store.isBusy(emiID) }

    var body: some View {
        Group {
            if let emi {
                content(emi)
            } else if store.isRefreshing {
                ProgressView()
            } else {
                ContentUnavailableView("EMI Not Found", systemImage: "tray")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(emi?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .emilyErrorAlert($actionError)
    }

    private func color(_ emi: EmilyEMI) -> Color {
        emi.isForOther ? EmilyColors.other : accentColor
    }

    private func content(_ emi: EmilyEMI) -> some View {
        List {
            Section {
                hero(emi)
                    .emilyPlainRow()
            }
            scheduleSection(emi)
            paymentsSection(emi)
            detailsSection(emi)
            Section {
                NavigationLink {
                    EmilyActivityView(emiID: emi.id)
                } label: {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }
            }
        }
        .refreshable { await store.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isBusy {
                    ProgressView()
                } else {
                    actionsMenu(emi)
                }
            }
        }
        .sheet(isPresented: $showingForm) {
            EmilyEMIFormSheet(editing: emi)
        }
        .sheet(item: $payMode) { mode in
            EmilyPaySheet(emi: emi, mode: mode, today: store.today)
        }
        .sheet(item: $editedPayment) { payment in
            EmilyPaymentEditSheet(payment: payment)
        }
        .confirmationDialog(
            "Archive this EMI?", isPresented: $confirmingArchive, titleVisibility: .visible
        ) {
            Button("Archive", role: .destructive) {
                perform { try await store.setEMIArchived(id: emi.id, true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It no longer counts towards your totals. You can restore it at any time.")
        }
        .confirmationDialog(
            "Mark \(undoneMonth?.period.fullLabel ?? "") as unpaid?",
            isPresented: Binding(get: { undoneMonth != nil }, set: { if !$0 { undoneMonth = nil } }),
            titleVisibility: .visible,
            presenting: undoneMonth
        ) { month in
            Button("Mark Unpaid", role: .destructive) {
                perform { try await store.undoPaid(emiID: emi.id, period: month.period) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This deletes the instalment payment recorded for that month.")
        }
        .confirmationDialog(
            "Delete this payment?",
            isPresented: Binding(get: { deletedPayment != nil }, set: { if !$0 { deletedPayment = nil } }),
            titleVisibility: .visible,
            presenting: deletedPayment
        ) { payment in
            Button("Delete Payment", role: .destructive) {
                perform { try await store.deletePayment(payment) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { payment in
            Text("\(payment.kind.title) of \(EmilyMoney.format(payment.amountPaise)) for \(payment.period.fullLabel).")
        }
    }

    // MARK: - Actions

    @ViewBuilder
    private func actionsMenu(_ emi: EmilyEMI) -> some View {
        let canPay = !emi.isArchived && emi.remainingPaise > 0 && store.allows(.paymentsWrite)
        Menu {
            if store.allows(.emisWrite) {
                Button {
                    showingForm = true
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
            }
            if canPay {
                Button {
                    payMode = .prepay
                } label: {
                    Label("Record Prepayment", systemImage: "plus.circle")
                }
                if store.allows(.emisWrite) {
                    Button {
                        payMode = .foreclose
                    } label: {
                        Label("Foreclose", systemImage: "flag.checkered")
                    }
                }
            }
            if store.allows(.emisArchive) {
                Divider()
                if emi.isArchived {
                    Button {
                        perform { try await store.setEMIArchived(id: emi.id, false) }
                    } label: {
                        Label("Restore", systemImage: "arrow.uturn.backward")
                    }
                } else {
                    Button(role: .destructive) {
                        confirmingArchive = true
                    } label: {
                        Label("Archive", systemImage: "archivebox")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Actions")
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

    // MARK: - Sections

    private func hero(_ emi: EmilyEMI) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(emi.merchant)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("\(EmilyMoney.format(emi.amountPaise)) a month")
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                statusBadge(emi)
            }
            EmilyBar(fraction: emi.progress, color: color(emi))
            Text("\(emi.paidMonths) of \(emi.durationMonths) months paid")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { amountTiles(emi) }
                VStack(spacing: 10) { amountTiles(emi) }
            }

            if let next = emi.nextDue {
                nextDue(next, emi: emi)
            }
        }
        .padding(18)
        .liquidGlassRounded(tint: color(emi).opacity(0.10))
    }

    @ViewBuilder
    private func amountTiles(_ emi: EmilyEMI) -> some View {
        amountTile("Paid", emi.paidPaise)
        amountTile("Remaining", emi.remainingPaise)
        amountTile("Total", emi.totalPaise)
    }

    private func amountTile(_ title: LocalizedStringKey, _ paise: Int64) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(EmilyMoney.format(paise))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func nextDue(_ next: EmilyNextDue, emi: EmilyEMI) -> some View {
        let tint = next.overdue ? EmilyColors.overdue : color(emi)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(next.overdue
                    ? "Overdue since \(EmilyDay.label(next.dueDate))"
                    : "Due \(EmilyDay.label(next.dueDate))")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(next.overdue ? EmilyColors.overdue : Color.primary)
                Text(EmilyMoney.format(next.amountPaise))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if !emi.isArchived, store.allows(.paymentsWrite) {
                Button("Mark Paid") {
                    perform { try await store.markPaid(emiID: emi.id, period: next.period) }
                }
                .font(.footnote.weight(.semibold))
                .liquidGlassPrimary()
                .controlSize(.small)
                .disabled(isBusy)
            }
        }
        .padding(12)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func statusBadge(_ emi: EmilyEMI) -> some View {
        let label: String
        let tint: Color
        if emi.isArchived {
            label = String(localized: "Archived")
            tint = .secondary
        } else if emi.overdueCount > 0 {
            label = String(localized: "Overdue")
            tint = EmilyColors.overdue
        } else {
            switch emi.status {
            case .active:
                label = String(localized: "Active")
                tint = color(emi)
            case .upcoming:
                label = String(localized: "Upcoming")
                tint = .orange
            case .done:
                label = emi.foreclosed ? String(localized: "Foreclosed") : String(localized: "Paid Off")
                tint = .green
            }
        }
        return Text(label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: Capsule())
    }

    private func scheduleSection(_ emi: EmilyEMI) -> some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 8)], spacing: 8) {
                ForEach(emi.months) { month in
                    monthTile(month, emi: emi)
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text("Schedule")
        } footer: {
            Text(emi.isArchived
                ? "Restore this EMI to record payments."
                : "Tap a month to mark it paid. Tap a paid month to undo it.")
        }
    }

    private func monthTile(_ month: EmilyInstalment, emi: EmilyEMI) -> some View {
        let tint: Color
        let icon: String
        let state: String
        if month.paid {
            tint = color(emi)
            icon = "checkmark.circle.fill"
            state = String(localized: "Paid")
        } else if month.overdue {
            tint = EmilyColors.overdue
            icon = "exclamationmark.circle.fill"
            state = String(localized: "Overdue")
        } else if month.isPartlyPaid {
            tint = EmilyColors.partial
            icon = "circle.lefthalf.filled"
            state = String(localized: "Partly paid")
        } else {
            tint = .secondary
            icon = "circle"
            state = month.dueToday ? String(localized: "Due today") : String(localized: "Unpaid")
        }
        let isAllowed = store.allows(month.paid ? .paymentsDelete : .paymentsWrite)
        return Button {
            if !month.paid {
                perform { try await store.markPaid(emiID: emi.id, period: month.period) }
            } else if emi.regularPayment(in: month.period) != nil {
                undoneMonth = month
            } else {
                actionError = EmilyError.monthPaidOtherwise.localizedDescription
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(month.period.compactLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(LiquidGlassPressStyle())
        .disabled(emi.isArchived || isBusy || !isAllowed)
        .accessibilityLabel("\(month.period.fullLabel), \(state)")
    }

    private func paymentsSection(_ emi: EmilyEMI) -> some View {
        Section("Payments") {
            if emi.payments.isEmpty {
                Text("No payments recorded.")
                    .foregroundStyle(.secondary)
            }
            ForEach(emi.payments.sorted { ($0.paidOn, $0.id) > ($1.paidOn, $1.id) }) { payment in
                Button {
                    editedPayment = payment
                } label: {
                    paymentRow(payment)
                }
                .disabled(isBusy || !store.allows(.paymentsWrite))
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if store.allows(.paymentsDelete) {
                        Button("Delete") { deletedPayment = payment }
                            .tint(.red)
                    }
                }
            }
        }
    }

    private func paymentRow(_ payment: EmilyPayment) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(payment.kind.title) · \(payment.period.compactLabel)")
                    .foregroundStyle(Color.primary)
                Text(([EmilyDay.label(payment.paidOn), payment.method, payment.note].filter { !$0.isEmpty })
                    .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 8)
            Text(EmilyMoney.format(payment.amountPaise))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
        }
        .contentShape(Rectangle())
    }

    private func detailsSection(_ emi: EmilyEMI) -> some View {
        Section("Details") {
            LabeledContent("Runs", value: "\(emi.startMonth.compactLabel) – \(emi.endMonth.compactLabel)")
            LabeledContent("Due Day", value: "\(emi.dueDay)")
            if let account = emi.accountLabel {
                LabeledContent("Account", value: account)
            }
            LabeledContent(
                "Paid For",
                value: emi.isForOther ? emi.beneficiaryName ?? "" : String(localized: "Me")
            )
            if let day = emi.foreclosedOn {
                LabeledContent("Foreclosed", value: EmilyDay.label(day))
            }
            if emi.cost.noCostEmi {
                LabeledContent("Interest", value: String(localized: "No-cost EMI"))
            } else if let rate = emi.cost.interestRateBps {
                LabeledContent("Interest Rate", value: EmilyMoney.rateLabel(rate))
            }
            if let principal = emi.cost.principalPaise {
                LabeledContent("Principal", value: EmilyMoney.format(principal))
            }
            if let interest = emi.cost.totalInterestPaise {
                LabeledContent("Total Interest", value: EmilyMoney.format(interest))
            }
            if emi.cost.processingFeePaise > 0 {
                LabeledContent("Processing Fee", value: EmilyMoney.format(emi.cost.processingFeePaise))
            }
            LabeledContent("Total Cost", value: EmilyMoney.format(emi.cost.totalPayablePaise))
            if !emi.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(emi.tags) { EmilyTagChip(tag: $0) }
                    }
                }
            }
            if !emi.note.isEmpty {
                Text(emi.note)
                    .font(.subheadline)
            }
        }
    }
}
