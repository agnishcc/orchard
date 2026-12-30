import Foundation

enum EmilyStatusFilter: String, CaseIterable, Identifiable, Sendable {
    case active
    case overdue
    case upcoming
    case done
    case all
    case archived

    var id: String { rawValue }

    var title: String {
        switch self {
        case .active: String(localized: "Active")
        case .overdue: String(localized: "Overdue")
        case .upcoming: String(localized: "Upcoming")
        case .done: String(localized: "Done")
        case .all: String(localized: "All")
        case .archived: String(localized: "Archived")
        }
    }
}

enum EmilySort: String, CaseIterable, Identifiable, Sendable {
    case due
    case amount
    case remaining
    case name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .due: String(localized: "Next Due")
        case .amount: String(localized: "Monthly Amount")
        case .remaining: String(localized: "Remaining")
        case .name: String(localized: "Name")
        }
    }
}

struct EmilyFilter: Equatable, Sendable {
    var status = EmilyStatusFilter.active
    var query = ""
    var beneficiary: EmilyBeneficiary?
    var accountID: String?
    var tagID: String?
    var sort = EmilySort.due

    /// Whether the filter sheet is narrowing the list.
    var hasExtraFilters: Bool {
        beneficiary != nil || accountID != nil || tagID != nil
    }

    func apply(to emis: [EmilyEMI]) -> [EmilyEMI] {
        emis.filter(matches).sorted(by: isOrdered)
    }

    private func matches(_ emi: EmilyEMI) -> Bool {
        guard emi.isArchived == (status == .archived) else { return false }
        switch status {
        case .active: guard emi.status == .active else { return false }
        case .upcoming: guard emi.status == .upcoming else { return false }
        case .done: guard emi.status == .done else { return false }
        case .overdue: guard emi.overdueCount > 0 else { return false }
        case .all, .archived: break
        }
        if let beneficiary, emi.beneficiary != beneficiary { return false }
        if let accountID, emi.accountId != accountID { return false }
        if let tagID, !emi.tags.contains(where: { $0.id == tagID }) { return false }

        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let texts = [emi.name, emi.merchant, emi.note, emi.beneficiaryName ?? "", emi.accountLabel ?? ""]
            + emi.tags.map(\.name)
        return texts.contains { $0.localizedCaseInsensitiveContains(needle) }
    }

    private func isOrdered(_ lhs: EmilyEMI, _ rhs: EmilyEMI) -> Bool {
        switch sort {
        case .due:
            // Settled EMIs have no next due date, so they go last.
            let left = lhs.nextDue?.dueDate ?? "9999"
            let right = rhs.nextDue?.dueDate ?? "9999"
            if left != right { return left < right }
        case .amount:
            if lhs.amountPaise != rhs.amountPaise { return lhs.amountPaise > rhs.amountPaise }
        case .remaining:
            if lhs.remainingPaise != rhs.remainingPaise { return lhs.remainingPaise > rhs.remainingPaise }
        case .name:
            break
        }
        let order = lhs.name.localizedStandardCompare(rhs.name)
        return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }
}
