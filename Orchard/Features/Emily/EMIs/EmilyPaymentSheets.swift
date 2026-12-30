import SwiftUI
import UIKit

/// Records a prepayment, or settles the whole EMI.
struct EmilyPaySheet: View {
    enum Mode: String, Identifiable {
        case prepay
        case foreclose

        var id: String { rawValue }
    }

    @Environment(EmilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let emi: EmilyEMI
    private let mode: Mode

    @State private var amount: String
    @State private var period: EmilyMonth
    @State private var isToday = true
    @State private var date: Date
    @State private var method = ""
    @State private var note = ""
    /// One key for every try from this sheet, so a retry can't pay twice.
    @State private var idempotencyKey = UUID().uuidString
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(emi: EmilyEMI, mode: Mode, today: String) {
        self.emi = emi
        self.mode = mode
        _amount = State(initialValue: mode == .foreclose ? EmilyMoney.editable(emi.remainingPaise) : "")
        _period = State(initialValue: emi.nextDue?.period ?? EmilyMonth(day: today) ?? emi.endMonth)
        _date = State(initialValue: EmilyDay.date(from: today) ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EmilyAmountField(title: "Amount (₹)", text: $amount)
                    if mode == .prepay {
                        EmilyMonthPicker(title: "Counts Towards", month: $period)
                    }
                    Toggle("Paid Today", isOn: $isToday)
                    if !isToday {
                        DatePicker("Paid On", selection: $date, displayedComponents: .date)
                    }
                } footer: {
                    Text(mode == .prepay
                        ? "\(EmilyMoney.format(emi.remainingPaise)) is left to pay on \(emi.name)."
                        : "This settles \(emi.name) and closes its remaining months. Enter what the lender charged; \(EmilyMoney.format(emi.remainingPaise)) is left on the schedule.")
                }
                Section {
                    EmilyMethodField(method: $method)
                    TextField("Note (optional)", text: $note)
                }
                if let errorMessage {
                    Section {
                        EmilyNotice(message: errorMessage)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(isSaving)
            .navigationTitle(mode == .prepay ? "Prepayment" : "Foreclose EMI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(mode == .prepay ? "Record" : "Foreclose", action: save)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                guard let paise = EmilyMoney.parse(amount) else {
                    throw EmilyError.rejected(String(localized: "Enter an amount above zero, with at most two decimals."))
                }
                let checkedMethod = try EmilyRule.optionalText(method, String(localized: "Method"), max: 40)
                let checkedNote = try EmilyRule.optionalText(note, String(localized: "Note"), max: 200)
                // Without a day the server uses its own today.
                let paidOn = isToday ? nil : EmilyDay.string(from: date)
                switch mode {
                case .prepay:
                    try await store.addPayment(
                        emiID: emi.id,
                        EmilyNewPayment(
                            period: period, kind: .prepay, amountPaise: paise,
                            paidOn: paidOn, method: checkedMethod, note: checkedNote
                        ),
                        idempotencyKey: idempotencyKey
                    )
                case .foreclose:
                    try await store.foreclose(
                        id: emi.id,
                        EmilyForeclosure(amountPaise: paise, paidOn: paidOn, method: checkedMethod, note: checkedNote),
                        idempotencyKey: idempotencyKey
                    )
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct EmilyPaymentEditSheet: View {
    @Environment(EmilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let payment: EmilyPayment

    @State private var amount: String
    @State private var period: EmilyMonth
    @State private var date: Date
    @State private var method: String
    @State private var note: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(payment: EmilyPayment) {
        self.payment = payment
        _amount = State(initialValue: EmilyMoney.editable(payment.amountPaise))
        _period = State(initialValue: payment.period)
        _date = State(initialValue: EmilyDay.date(from: payment.paidOn) ?? .now)
        _method = State(initialValue: payment.method)
        _note = State(initialValue: payment.note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(payment.kind.title) {
                    EmilyAmountField(title: "Amount (₹)", text: $amount)
                    EmilyMonthPicker(title: "Month", month: $period)
                    DatePicker("Paid On", selection: $date, displayedComponents: .date)
                }
                Section {
                    EmilyMethodField(method: $method)
                    TextField("Note (optional)", text: $note)
                }
                if let errorMessage {
                    Section {
                        EmilyNotice(message: errorMessage)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(isSaving)
            .navigationTitle("Edit Payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", action: save)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                guard let paise = EmilyMoney.parse(amount) else {
                    throw EmilyError.rejected(String(localized: "Enter an amount above zero, with at most two decimals."))
                }
                try await store.updatePayment(payment, EmilyPaymentEdit(
                    period: period,
                    amountPaise: paise,
                    paidOn: EmilyDay.string(from: date),
                    method: EmilyRule.optionalText(method, String(localized: "Method"), max: 40),
                    note: EmilyRule.optionalText(note, String(localized: "Note"), max: 200)
                ))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
