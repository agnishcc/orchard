import Foundation

/// Everything the EMI form edits. Creating and editing send the same fields.
struct EmilyEMIFields: Encodable, Equatable, Sendable {
    var name: String
    var merchant: String
    var amountPaise: Int64
    var durationMonths: Int
    var startMonth: EmilyMonth
    var dueDay: Int
    var note: String
    var beneficiary: EmilyBeneficiary
    var beneficiaryName: String?
    var accountId: String?
    var tagIds: [String]
    var principalPaise: Int64?
    var interestRateBps: Int?
    var processingFeePaise: Int64
    var noCostEmi: Bool
    /// Set when editing, so the server refuses to overwrite a newer version.
    var expectedVersion: Int?

    private enum CodingKeys: String, CodingKey {
        case name, merchant, amountPaise, durationMonths, startMonth, dueDay, note
        case beneficiary, beneficiaryName, accountId, tagIds
        case principalPaise, interestRateBps, processingFeePaise, noCostEmi, expectedVersion
    }

    /// Writes empty fields as null rather than leaving them out, which means "no change".
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(merchant, forKey: .merchant)
        try container.encode(amountPaise, forKey: .amountPaise)
        try container.encode(durationMonths, forKey: .durationMonths)
        try container.encode(startMonth, forKey: .startMonth)
        try container.encode(dueDay, forKey: .dueDay)
        try container.encode(note, forKey: .note)
        try container.encode(beneficiary, forKey: .beneficiary)
        try container.encode(beneficiaryName, forKey: .beneficiaryName)
        try container.encode(accountId, forKey: .accountId)
        try container.encode(tagIds, forKey: .tagIds)
        try container.encode(principalPaise, forKey: .principalPaise)
        try container.encode(interestRateBps, forKey: .interestRateBps)
        try container.encode(processingFeePaise, forKey: .processingFeePaise)
        try container.encode(noCostEmi, forKey: .noCostEmi)
        try container.encodeIfPresent(expectedVersion, forKey: .expectedVersion)
    }

    /// Fields this edit emptied that the saved EMI still has. The server currently
    /// reads null as "no change" for them, so the user has to be told.
    func keptByServer(in saved: EmilyEMI) -> [String] {
        var kept: [String] = []
        if accountId == nil, saved.accountId != nil { kept.append(String(localized: "account")) }
        if principalPaise == nil, saved.cost.principalPaise != nil { kept.append(String(localized: "principal")) }
        if interestRateBps == nil, saved.cost.interestRateBps != nil { kept.append(String(localized: "interest rate")) }
        return kept
    }
}

struct EmilyAccountFields: Encodable, Equatable, Sendable {
    var name: String
    var issuer: String
    var kind: EmilyAccountKind
    /// Empty text clears it.
    var last4: String
    var statementDay: Int?
    var creditLimitPaise: Int64?

    private enum CodingKeys: String, CodingKey {
        case name, issuer, kind, last4, statementDay, creditLimitPaise
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(issuer, forKey: .issuer)
        try container.encode(kind, forKey: .kind)
        try container.encode(last4, forKey: .last4)
        try container.encode(statementDay, forKey: .statementDay)
        try container.encode(creditLimitPaise, forKey: .creditLimitPaise)
    }

    /// See `EmilyEMIFields.keptByServer(in:)`.
    func keptByServer(in saved: EmilyAccount) -> [String] {
        var kept: [String] = []
        if statementDay == nil, saved.statementDay != nil { kept.append(String(localized: "statement day")) }
        if creditLimitPaise == nil, saved.creditLimitPaise != nil { kept.append(String(localized: "credit limit")) }
        return kept
    }
}

/// A new payment. Without an amount the server uses the instalment, and without a day its today.
struct EmilyNewPayment: Encodable, Equatable, Sendable {
    var period: EmilyMonth
    var kind: EmilyPaymentKind
    var amountPaise: Int64?
    var paidOn: String?
    var method = ""
    var note = ""
}

/// One instalment in a bulk payment, which the server records completely or not at all.
struct EmilyBulkItem: Encodable, Equatable, Sendable {
    /// The most the server takes at once.
    static let limit = 100

    let emiId: String
    let period: EmilyMonth
    let amountPaise: Int64
    let kind = EmilyPaymentKind.regular

    private enum CodingKeys: String, CodingKey {
        case emiId, period, amountPaise, kind
    }
}

struct EmilyBulkPayment: Encodable, Equatable, Sendable {
    let items: [EmilyBulkItem]
}

struct EmilyBulkResult: Decodable, Sendable {
    let created: [EmilyPayment]
}

struct EmilyForeclosure: Encodable, Equatable, Sendable {
    var amountPaise: Int64
    var paidOn: String?
    var method = ""
    var note = ""
}

struct EmilyPaymentEdit: Encodable, Equatable, Sendable {
    var period: EmilyMonth
    var amountPaise: Int64
    var paidOn: String
    var method: String
    var note: String
}

struct EmilyNewTag: Encodable, Equatable, Sendable {
    var name: String
    var color: String?
}

/// Always a dry run. The server sends real reminders when this isn't true, so it can't be changed.
struct EmilyReminderCheck: Encodable, Sendable {
    let dryRun = true

    private enum CodingKeys: String, CodingKey {
        case dryRun
    }
}

// MARK: - Drafts

/// What is typed in the EMI form, checked against the server's rules before sending.
struct EmilyEMIDraft: Equatable {
    var name = ""
    var merchant = ""
    var amount = ""
    var duration = ""
    var startMonth: EmilyMonth
    var dueDay = 1
    var note = ""
    var beneficiary = EmilyBeneficiary.me
    var beneficiaryName = ""
    var accountID: String?
    var tagIDs: Set<String> = []
    var principal = ""
    var rate = ""
    var fee = ""
    var isNoCost = false

    init(startMonth: EmilyMonth) {
        self.startMonth = startMonth
    }

    init(_ emi: EmilyEMI) {
        name = emi.name
        merchant = emi.merchant
        amount = EmilyMoney.editable(emi.amountPaise)
        duration = String(emi.durationMonths)
        startMonth = emi.startMonth
        dueDay = emi.dueDay
        note = emi.note
        beneficiary = emi.beneficiary
        beneficiaryName = emi.beneficiaryName ?? ""
        accountID = emi.accountId
        tagIDs = Set(emi.tags.map(\.id))
        principal = emi.cost.principalPaise.map { EmilyMoney.editable($0) } ?? ""
        rate = emi.cost.noCostEmi ? "" : emi.cost.interestRateBps.map { EmilyMoney.editable(Int64($0)) } ?? ""
        fee = emi.cost.processingFeePaise == 0 ? "" : EmilyMoney.editable(emi.cost.processingFeePaise)
        isNoCost = emi.cost.noCostEmi
    }

    func fields(expectedVersion: Int? = nil) throws -> EmilyEMIFields {
        let name = try EmilyRule.text(self.name, String(localized: "Name"), max: 80)
        let merchant = try EmilyRule.text(self.merchant, String(localized: "Merchant"), max: 60)
        guard let amountPaise = EmilyMoney.parse(amount) else {
            throw EmilyError.rejected(String(localized: "Enter a monthly amount above zero, with at most two decimals."))
        }
        guard let months = Int(duration.trimmingCharacters(in: .whitespaces)), (1...600).contains(months) else {
            throw EmilyError.rejected(String(localized: "The number of months must be from 1 to 600."))
        }
        let person = beneficiary == .other
            ? try EmilyRule.text(beneficiaryName, String(localized: "Person"), max: 60)
            : nil
        let note = try EmilyRule.optionalText(self.note, String(localized: "Note"), max: 500)

        var principalPaise: Int64?
        if !EmilyRule.isBlank(principal) {
            guard let parsed = EmilyMoney.parse(principal) else {
                throw EmilyError.rejected(String(localized: "The principal isn't a valid amount."))
            }
            principalPaise = parsed
        }
        var rateBps: Int? = isNoCost ? 0 : nil
        if !isNoCost, !EmilyRule.isBlank(rate) {
            guard let parsed = EmilyMoney.parseRate(rate) else {
                throw EmilyError.rejected(String(localized: "The interest rate must be from 0 to 100, with at most two decimals."))
            }
            rateBps = parsed
        }
        var feePaise: Int64 = 0
        if !EmilyRule.isBlank(fee) {
            guard let parsed = EmilyMoney.parseFee(fee) else {
                throw EmilyError.rejected(String(localized: "The processing fee isn't a valid amount."))
            }
            feePaise = parsed
        }

        return EmilyEMIFields(
            name: name, merchant: merchant, amountPaise: amountPaise, durationMonths: months,
            startMonth: startMonth, dueDay: dueDay, note: note,
            beneficiary: beneficiary, beneficiaryName: person,
            accountId: accountID, tagIds: tagIDs.sorted(),
            principalPaise: principalPaise, interestRateBps: rateBps,
            processingFeePaise: feePaise, noCostEmi: isNoCost,
            expectedVersion: expectedVersion
        )
    }
}

/// Text rules shared by the forms.
enum EmilyRule {
    static func isBlank(_ raw: String) -> Bool {
        raw.allSatisfy(\.isWhitespace)
    }

    static func text(_ raw: String, _ label: String, max: Int) throws -> String {
        let value = try optionalText(raw, label, max: max)
        guard !value.isEmpty else {
            throw EmilyError.rejected(String(localized: "\(label) can't be empty."))
        }
        return value
    }

    static func optionalText(_ raw: String, _ label: String, max: Int) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.unicodeScalars.count <= max else {
            throw EmilyError.rejected(String(localized: "\(label) can have at most \(max) characters."))
        }
        return value
    }
}
