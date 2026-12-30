import Foundation

/// What an API token may do.
enum EmilyScope: String, CaseIterable, Sendable {
    case emisRead = "emis:read"
    case emisWrite = "emis:write"
    case emisArchive = "emis:archive"
    case paymentsRead = "payments:read"
    case paymentsWrite = "payments:write"
    case paymentsDelete = "payments:delete"
    case accountsRead = "accounts:read"
    case accountsWrite = "accounts:write"
    case tagsRead = "tags:read"
    case tagsWrite = "tags:write"
    case statsRead = "stats:read"
    case auditRead = "audit:read"
    case exportRead = "export:read"
    case remindersRun = "reminders:run"

    /// Needed only for one extra in Emily's settings.
    var isOptional: Bool {
        switch self {
        case .auditRead, .exportRead, .remindersRun: true
        default: false
        }
    }
}

struct EmilyAuthStatus: Decodable, Equatable, Sendable {
    let scopes: [String]

    func allows(_ scope: EmilyScope) -> Bool {
        scopes.contains(scope.rawValue)
    }

    /// Scopes Orchard uses that this token doesn't have, optional ones included.
    var missingScopes: [EmilyScope] {
        EmilyScope.allCases.filter { !allows($0) }
    }
}

struct EmilyErrorBody: Decodable, Sendable {
    let code: String
    let message: String
    let fields: [String: String]?
}

struct EmilyList<Item: Decodable & Sendable>: Decodable, Sendable {
    let items: [Item]
}

// MARK: - Accounts and tags

enum EmilyAccountKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case creditCard = "credit_card"
    case loan
    case bnpl
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .creditCard: String(localized: "Credit Card")
        case .loan: String(localized: "Loan")
        case .bnpl: String(localized: "Pay Later")
        case .other: String(localized: "Other")
        }
    }

    var systemImage: String {
        switch self {
        case .creditCard: "creditcard"
        case .loan: "building.columns"
        case .bnpl: "bag"
        case .other: "folder"
        }
    }
}

struct EmilyAccount: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let issuer: String
    let kind: EmilyAccountKind
    let last4: String?
    let statementDay: Int?
    let creditLimitPaise: Int64?
    let activeEmiCount: Int
    let monthlyActivePaise: Int64
    let remainingPaise: Int64
    /// The share of the limit still owed, from 0 to 1.
    let utilization: Double?
    let archivedAt: String?

    var isArchived: Bool { archivedAt != nil }

    var label: String {
        last4.map { "\(name) •• \($0)" } ?? name
    }
}

struct EmilyTag: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let color: String?
}

// MARK: - EMIs

enum EmilyBeneficiary: String, Codable, Sendable {
    case me = "self"
    case other
}

enum EmilyStatus: String, Decodable, Sendable {
    case active
    case upcoming
    case done
}

enum EmilyPaymentKind: String, Codable, Sendable {
    case regular
    case prepay
    case foreclosure

    var title: String {
        switch self {
        case .regular: String(localized: "Instalment")
        case .prepay: String(localized: "Prepayment")
        case .foreclosure: String(localized: "Foreclosure")
        }
    }
}

struct EmilyCost: Decodable, Equatable, Sendable {
    let principalPaise: Int64?
    let interestRateBps: Int?
    let processingFeePaise: Int64
    let noCostEmi: Bool
    let totalPayablePaise: Int64
    let totalInterestPaise: Int64?
}

struct EmilyInstalment: Decodable, Identifiable, Equatable, Sendable {
    let period: EmilyMonth
    let dueDate: String
    let scheduledPaise: Int64
    let paidPaise: Int64
    let paid: Bool
    let overdue: Bool
    let dueToday: Bool

    var id: EmilyMonth { period }

    var isPartlyPaid: Bool { !paid && paidPaise > 0 }
}

struct EmilyNextDue: Decodable, Equatable, Sendable {
    let period: EmilyMonth
    let dueDate: String
    let amountPaise: Int64
    let daysUntil: Int
    let overdue: Bool
}

struct EmilyPayment: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let emiId: String
    let period: EmilyMonth
    let amountPaise: Int64
    let paidOn: String
    let method: String
    let kind: EmilyPaymentKind
    let note: String
}

struct EmilyEMI: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let merchant: String
    let amountPaise: Int64
    let durationMonths: Int
    let startMonth: EmilyMonth
    let endMonth: EmilyMonth
    let dueDay: Int
    let note: String
    let beneficiary: EmilyBeneficiary
    let beneficiaryName: String?
    let accountId: String?
    let accountName: String?
    let accountLast4: String?
    let tags: [EmilyTag]
    let cost: EmilyCost
    let version: Int
    let archivedAt: String?
    let status: EmilyStatus
    let foreclosed: Bool
    let foreclosedOn: String?
    let totalPaise: Int64
    let paidPaise: Int64
    let remainingPaise: Int64
    let paidMonths: Int
    let progress: Double
    let overdueCount: Int
    let overduePaise: Int64
    let nextDue: EmilyNextDue?
    let months: [EmilyInstalment]
    let payments: [EmilyPayment]

    var isArchived: Bool { archivedAt != nil }
    var isForOther: Bool { beneficiary == .other }

    var accountLabel: String? {
        guard let accountName else { return nil }
        return accountLast4.map { "\(accountName) •• \($0)" } ?? accountName
    }

    /// The payment that marking a month paid creates. The server allows one a month.
    func regularPayment(in period: EmilyMonth) -> EmilyPayment? {
        payments.first { $0.period == period && $0.kind == .regular }
    }

    /// What is still owed for a month, worked out the way the server does.
    func duePaise(in instalment: EmilyInstalment) -> Int64 {
        guard !instalment.paid else { return 0 }
        return min(max(instalment.scheduledPaise - instalment.paidPaise, 0), remainingPaise)
    }
}

struct EmilyEMIPage: Decodable, Sendable {
    let items: [EmilyEMI]
    let total: Int
}

// MARK: - Stats

struct EmilyStats: Decodable, Equatable, Sendable {
    struct Totals: Decodable, Equatable, Sendable {
        let totalEmis: Int
        let activeEmis: Int
        let upcomingEmis: Int
        let doneEmis: Int
        let overdueEmis: Int
        let overduePaise: Int64
        let monthlyActivePaise: Int64
        let totalScheduledPaise: Int64
        let totalPaidPaise: Int64
        let totalRemainingPaise: Int64
        let totalInterestPaise: Int64
        let totalProcessingFeePaise: Int64
    }

    struct Split: Decodable, Equatable, Sendable {
        let selfMonthlyPaise: Int64
        let otherMonthlyPaise: Int64
        let selfRemainingPaise: Int64
        let otherRemainingPaise: Int64
    }

    struct Horizon: Decodable, Equatable, Sendable {
        let monthsUntilDebtFree: Int
        let debtFreeDate: String?
    }

    struct Summary: Decodable, Equatable, Sendable {
        /// The server's today.
        let asOf: String
        let totals: Totals
        let split: Split
        let horizon: Horizon
    }

    struct Month: Decodable, Identifiable, Equatable, Sendable {
        let period: EmilyMonth
        let scheduledPaise: Int64
        let paidPaise: Int64
        let duePaise: Int64
        let emiCount: Int

        var id: EmilyMonth { period }
    }

    struct Account: Decodable, Identifiable, Equatable, Sendable {
        /// Nil for EMIs without an account.
        let accountId: String?
        let name: String
        let last4: String?
        let activeEmiCount: Int
        let monthlyActivePaise: Int64
        let remainingPaise: Int64

        var id: String { accountId ?? "" }
    }

    struct Tag: Decodable, Identifiable, Equatable, Sendable {
        let tagId: String
        let name: String
        let color: String?
        let activeEmiCount: Int
        let monthlyActivePaise: Int64
        let remainingPaise: Int64

        var id: String { tagId }
    }

    let summary: Summary
    /// Every month with an instalment, past ones included, oldest first.
    let monthlySchedule: [Month]
    let byAccount: [Account]
    let byTag: [Tag]
}

// MARK: - Activity

/// What the activity log can be narrowed to.
enum EmilyActivityType: String, CaseIterable, Identifiable, Sendable {
    case emi
    case payment
    case account
    case tag
    case token = "api_token"
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .emi: String(localized: "EMIs")
        case .payment: String(localized: "Payments")
        case .account: String(localized: "Accounts")
        case .tag: String(localized: "Tags")
        case .token: String(localized: "API Tokens")
        case .system: String(localized: "System")
        }
    }

    var systemImage: String {
        switch self {
        case .emi: "indianrupeesign.circle"
        case .payment: "checkmark.circle"
        case .account: "creditcard"
        case .tag: "tag"
        case .token: "key"
        case .system: "gearshape"
        }
    }
}

struct EmilyActivity: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let actor: String
    /// Text, so an entry of a kind this version doesn't know still shows.
    let entityType: String
    let summary: String
    let createdAt: String

    var type: EmilyActivityType? {
        EmilyActivityType(rawValue: entityType)
    }
}

/// The server doesn't say how many entries there are, only how many it returns at most.
struct EmilyActivityPage: Decodable, Sendable {
    let items: [EmilyActivity]
    let limit: Int
}

// MARK: - Reminders

/// What the server's reminder check would send now.
struct EmilyReminderPreview: Decodable, Equatable, Sendable {
    struct Item: Decodable, Equatable, Sendable {
        let emiId: String
        let emiName: String
        let period: EmilyMonth
        let dueDate: String
        let amountPaise: Int64
        let kind: String
        let status: String

        var wasAlreadySent: Bool { status == "skipped_already_sent" }

        var kindTitle: String {
            switch kind {
            case "overdue": String(localized: "Overdue")
            case "due_today": String(localized: "Due today")
            case "due_soon": String(localized: "Due soon")
            default: kind
            }
        }
    }

    /// False when the server has nowhere to send reminders.
    let configured: Bool
    let deliveries: [Item]
}

enum EmilyExportKind: String, CaseIterable, Identifiable, Sendable {
    case emis
    case payments

    var id: String { rawValue }
    var fileName: String { "emily-\(rawValue).csv" }

    var title: String {
        switch self {
        case .emis: String(localized: "Export EMIs")
        case .payments: String(localized: "Export Payments")
        }
    }
}
