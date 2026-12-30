import Foundation
import Observation

enum EmilyConnectionHealth: Equatable, Sendable {
    case notConfigured
    case checking
    /// `missing` are the scopes Orchard uses that the token lacks.
    case connected(missing: [EmilyScope])
    case failed(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var shortLabel: String {
        switch self {
        case .notConfigured: String(localized: "Not Connected")
        case .checking: String(localized: "Checking…")
        case .connected: String(localized: "Connected")
        case .failed: String(localized: "Disconnected")
        }
    }
}

/// An instalment that can go in a bulk payment.
struct EmilyDueItem: Identifiable, Equatable, Sendable {
    let emi: EmilyEMI
    let instalment: EmilyInstalment

    var id: String { emi.id }
    var amountPaise: Int64 { emi.duePaise(in: instalment) }

    var request: EmilyBulkItem {
        EmilyBulkItem(emiId: emi.id, period: instalment.period, amountPaise: amountPaise)
    }
}

/// Everything loaded from the Emily server. Nothing is kept on the device.
@MainActor
@Observable
final class EmilyStore {
    static let shared = EmilyStore()

    /// A payment whose outcome is unknown. Sending exactly this again can't record it twice.
    private struct Unsettled<Payment: Equatable & Sendable> {
        let key = UUID().uuidString
        let payment: Payment
    }

    private(set) var health: EmilyConnectionHealth
    private(set) var emis: [EmilyEMI] = []
    private(set) var accounts: [EmilyAccount] = []
    private(set) var tags: [EmilyTag] = []
    private(set) var stats: EmilyStats?
    private(set) var errorMessage: String?
    private(set) var lastRefreshedAt: Date?
    /// EMIs, accounts and tags with a change on its way.
    private(set) var busyIDs: Set<String> = []

    /// Kept here so Accounts can open the EMI list already filtered.
    var filter = EmilyFilter()

    private var activeRefreshes = 0

    /// Only the newest refresh may show its results. An older one can hold data
    /// from before a change.
    @ObservationIgnored
    private var refreshNumber = 0

    @ObservationIgnored
    private var unsettledMonths: [String: Unsettled<EmilyNewPayment>] = [:]

    @ObservationIgnored
    private var unsettledBulk: Unsettled<EmilyBulkPayment>?

    @ObservationIgnored
    private let settings: EmilySettings

    @ObservationIgnored
    private let client: EmilyClient

    init(settings: EmilySettings = .shared, client: EmilyClient = EmilyClient()) {
        self.settings = settings
        self.client = client
        self.health = settings.connection == nil ? .notConfigured : .checking
    }

    var isRefreshing: Bool { activeRefreshes > 0 }
    var hasLoaded: Bool { lastRefreshedAt != nil }
    var visibleEMIs: [EmilyEMI] { filter.apply(to: emis) }

    /// The server's today, as `YYYY-MM-DD`.
    var today: String {
        stats?.summary.asOf ?? EmilyDay.serverToday()
    }

    /// Unpaid instalments of the server's current month, earliest first.
    var dueThisMonth: [EmilyDueItem] {
        guard let month = EmilyMonth(day: today) else { return [] }
        return emis
            .filter { !$0.isArchived }
            .compactMap { emi in
                emi.months.first { $0.period == month }.map { EmilyDueItem(emi: emi, instalment: $0) }
            }
            .filter { $0.amountPaise > 0 }
            .sorted { ($0.instalment.dueDate, $0.emi.name, $0.id) < ($1.instalment.dueDate, $1.emi.name, $1.id) }
    }

    func emi(id: String) -> EmilyEMI? {
        emis.first { $0.id == id }
    }

    func isBusy(_ id: String) -> Bool {
        busyIDs.contains(id)
    }

    /// Whether the token may do this. Assumed until the server has said otherwise.
    func allows(_ scope: EmilyScope) -> Bool {
        if case .connected(let missing) = health { return !missing.contains(scope) }
        return true
    }

    // MARK: - Loading

    func refreshIfStale(now: Date = .now) async {
        guard !isRefreshing else { return }
        if let lastRefreshedAt, now.timeIntervalSince(lastRefreshedAt) < 300 { return }
        await refresh()
    }

    func refresh() async {
        guard let connection = settings.resolveConnection() else {
            clear()
            return
        }
        // Its own task, so SwiftUI cancelling a pull to refresh doesn't stop it.
        await Task { await load(connection) }.value
    }

    private func load(_ connection: EmilyConnection) async {
        refreshNumber += 1
        let number = refreshNumber
        activeRefreshes += 1
        defer { activeRefreshes -= 1 }
        if !health.isConnected { health = .checking }

        do {
            let client = self.client
            let auth = try await client.authStatus(connection)
            guard auth.allows(.emisRead) else { throw EmilyError.missingReadScope }
            async let newEMIs: [EmilyEMI] = try await client.allEMIs(connection)
            async let newAccounts: [EmilyAccount] = try await (auth.allows(.accountsRead) ? client.accounts(connection) : [])
            async let newTags: [EmilyTag] = try await (auth.allows(.tagsRead) ? client.tags(connection) : [])
            async let newStats: EmilyStats? = try await (auth.allows(.statsRead) ? client.stats(connection) : nil)
            let loaded = try await (emis: newEMIs, accounts: newAccounts, tags: newTags, stats: newStats)

            guard number == refreshNumber else { return }
            emis = loaded.emis
            accounts = loaded.accounts
            tags = loaded.tags
            stats = loaded.stats
            health = .connected(missing: auth.missingScopes)
            errorMessage = nil
            lastRefreshedAt = .now
            forgetSettledPayments()
        } catch {
            guard number == refreshNumber else { return }
            health = .failed(error.localizedDescription)
            errorMessage = error.localizedDescription
        }
    }

    /// The newest copy of one EMI, for a form that found its own out of date.
    func latestEMI(id: String) async throws -> EmilyEMI {
        try await client.emi(connected(), id: id)
    }

    func activity(type: EmilyActivityType?, entityID: String?, offset: Int) async throws -> EmilyActivityPage {
        try await client.activity(connected(), type: type, entityID: entityID, offset: offset)
    }

    func exportCSV(_ kind: EmilyExportKind, includeArchived: Bool) async throws -> Data {
        try await client.exportCSV(connected(), kind, includeArchived: includeArchived)
    }

    func previewReminders() async throws -> EmilyReminderPreview {
        try await client.previewReminders(connected())
    }

    private func connected() throws -> EmilyConnection {
        guard let connection = settings.resolveConnection() else { throw EmilyError.notConfigured }
        return connection
    }

    // MARK: - Connection

    /// Checks the address and token, saves them, and returns the scopes the token lacks.
    func connect(address: String, token: String) async throws -> [EmilyScope] {
        guard let url = EmilyAddress.parse(address) else { throw EmilyError.invalidURL }
        let candidate = EmilyConnection(
            baseURL: url,
            apiToken: token.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let auth = try await client.authStatus(candidate)
        guard auth.allows(.emisRead) else { throw EmilyError.missingReadScope }
        guard settings.saveConnection(candidate) else { throw EmilyError.keychain }
        clear()
        await refresh()
        return auth.missingScopes
    }

    func disconnect() throws {
        guard settings.disconnect() else { throw EmilyError.keychain }
        clear()
    }

    private func clear() {
        refreshNumber += 1
        health = settings.connection == nil ? .notConfigured : .checking
        emis = []
        accounts = []
        tags = []
        stats = nil
        errorMessage = nil
        lastRefreshedAt = nil
        unsettledMonths = [:]
        unsettledBulk = nil
        filter = EmilyFilter()
    }

    // MARK: - EMIs

    /// Use one `idempotencyKey` for every try at adding the same EMI.
    func createEMI(_ fields: EmilyEMIFields, idempotencyKey: String) async throws {
        try await change {
            _ = try await client.createEMI($0, fields: fields, idempotencyKey: idempotencyKey)
        }
    }

    func updateEMI(id: String, fields: EmilyEMIFields) async throws -> EmilyEMI {
        try await change(id) {
            try await client.updateEMI($0, id: id, fields: fields)
        }
    }

    func setEMIArchived(id: String, _ archived: Bool) async throws {
        try await change(id) {
            _ = try await client.setEMIArchived($0, id: id, archived: archived)
        }
    }

    /// Use one `idempotencyKey` for every try at the same foreclosure.
    func foreclose(id: String, _ foreclosure: EmilyForeclosure, idempotencyKey: String) async throws {
        try await change(id) {
            _ = try await client.foreclose($0, id: id, foreclosure: foreclosure, idempotencyKey: idempotencyKey)
        }
    }

    // MARK: - Payments

    /// Records what is still owed for one month, dated the server's today.
    func markPaid(emiID: String, period: EmilyMonth) async throws {
        guard !isBusy(emiID), let emi = self.emi(id: emiID) else { return }
        let slot = Self.slot(emiID, period)
        let due = emi.months.first { $0.period == period }.map { emi.duePaise(in: $0) }
        let unsettled = unsettledMonths[slot]
            ?? Unsettled(payment: EmilyNewPayment(period: period, kind: .regular, amountPaise: due))
        unsettledMonths[slot] = unsettled
        do {
            try await change(emiID) {
                _ = try await client.createPayment(
                    $0, emiID: emiID, payment: unsettled.payment, idempotencyKey: unsettled.key
                )
            }
            unsettledMonths[slot] = nil
        } catch {
            if Self.changedNothing(error) { unsettledMonths[slot] = nil }
            throw error
        }
    }

    /// Records several instalments at once: all of them, or none if the server refuses one.
    func markPaid(_ items: [EmilyBulkItem]) async throws {
        let payment = EmilyBulkPayment(items: items)
        let unsettled: Unsettled<EmilyBulkPayment>
        if let earlier = unsettledBulk, earlier.payment == payment {
            unsettled = earlier
        } else {
            unsettled = Unsettled(payment: payment)
        }
        unsettledBulk = unsettled
        do {
            try await change {
                _ = try await client.createPayments($0, payment, idempotencyKey: unsettled.key)
            }
            unsettledBulk = nil
        } catch {
            if Self.changedNothing(error) { unsettledBulk = nil }
            throw error
        }
    }

    func undoPaid(emiID: String, period: EmilyMonth) async throws {
        guard !isBusy(emiID) else { return }
        guard let payment = emi(id: emiID)?.regularPayment(in: period) else {
            throw EmilyError.monthPaidOtherwise
        }
        try await deletePayment(payment)
    }

    /// Use one `idempotencyKey` for every try at the same payment.
    func addPayment(emiID: String, _ payment: EmilyNewPayment, idempotencyKey: String) async throws {
        try await change(emiID) {
            _ = try await client.createPayment($0, emiID: emiID, payment: payment, idempotencyKey: idempotencyKey)
        }
    }

    func updatePayment(_ payment: EmilyPayment, _ edit: EmilyPaymentEdit) async throws {
        try await change(payment.emiId) {
            _ = try await client.updatePayment($0, id: payment.id, edit: edit)
        }
    }

    func deletePayment(_ payment: EmilyPayment) async throws {
        // Sending an old key again would replay the deleted payment instead of adding one.
        unsettledMonths[Self.slot(payment.emiId, payment.period)] = nil
        unsettledBulk = nil
        try await change(payment.emiId) {
            try await client.deletePayment($0, id: payment.id)
        }
    }

    // MARK: - Accounts and tags

    func createAccount(_ fields: EmilyAccountFields) async throws {
        try await change {
            _ = try await client.createAccount($0, fields: fields)
        }
    }

    func updateAccount(id: String, fields: EmilyAccountFields) async throws -> EmilyAccount {
        try await change(id) {
            try await client.updateAccount($0, id: id, fields: fields)
        }
    }

    func setAccountArchived(id: String, _ archived: Bool) async throws {
        try await change(id) {
            _ = try await client.setAccountArchived($0, id: id, archived: archived)
        }
    }

    func createTag(name: String, color: String?) async throws -> EmilyTag {
        try await change {
            try await client.createTag($0, tag: EmilyNewTag(name: name, color: color))
        }
    }

    func deleteTag(id: String) async throws {
        try await change(id) {
            try await client.deleteTag($0, id: id)
        }
        if filter.tagID == id { filter.tagID = nil }
    }

    // MARK: - Changes

    /// Sends a change, then reloads, since one payment also moves totals and accounts.
    private func change<T: Sendable>(
        _ id: String? = nil,
        _ request: @MainActor (EmilyConnection) async throws -> T
    ) async throws -> T {
        let connection = try connected()
        if let id { busyIDs.insert(id) }
        defer {
            if let id { busyIDs.remove(id) }
        }
        do {
            let result = try await request(connection)
            await refresh()
            return result
        } catch {
            // The change may have gone through anyway. Show the error without waiting to find out.
            Task { await refresh() }
            throw error
        }
    }

    private static func changedNothing(_ error: any Error) -> Bool {
        (error as? EmilyError)?.isDefinitiveRejection == true
    }

    private static func slot(_ emiID: String, _ period: EmilyMonth) -> String {
        "\(emiID) \(period.rawValue)"
    }

    /// Once a month shows as paid, its request is no longer in doubt.
    private func forgetSettledPayments() {
        guard !unsettledMonths.isEmpty || unsettledBulk != nil else { return }
        let paid = Set(emis.flatMap { emi in
            emi.payments.filter { $0.kind == .regular }.map { Self.slot(emi.id, $0.period) }
        })
        unsettledMonths = unsettledMonths.filter { !paid.contains($0.key) }
        if let bulk = unsettledBulk,
           bulk.payment.items.contains(where: { paid.contains(Self.slot($0.emiId, $0.period)) }) {
            unsettledBulk = nil
        }
    }
}
