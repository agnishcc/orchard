import Foundation

enum EmilyError: LocalizedError, Equatable, Sendable {
    case notConfigured
    case invalidURL
    case unauthorized(String)
    /// The token lacks a scope.
    case forbidden(String)
    case notFound(String)
    case conflict(code: String, message: String)
    case rejected(String)
    case server(status: Int, message: String)
    case tlsUntrusted
    case unreachable(String)
    case unreadableResponse
    case missingReadScope
    case keychain
    case monthPaidOtherwise

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            String(localized: "Emily isn't connected to a server.")
        case .invalidURL:
            String(localized: "Enter a valid server address, for example https://emily.example.com.")
        case .unauthorized(let message):
            String(localized: "The server rejected the API token: \(message)")
        case .forbidden(let message):
            String(localized: "The API token isn't allowed to do this: \(message)")
        case .conflict(code: "version_conflict", message: _):
            String(localized: "This EMI was changed somewhere else since you opened it. Load the latest version before saving.")
        case .conflict(code: "idempotency_conflict", message: _):
            String(localized: "An earlier try with different details was already saved. Close this and check the list before trying again.")
        case .conflict(code: "duplicate_resource", message: _):
            String(localized: "This already exists on the server. A month can have one instalment payment, and tag names can't repeat.")
        case .notFound(let message), .conflict(code: _, message: let message), .rejected(let message),
             .server(status: _, message: let message), .unreachable(let message):
            message
        case .tlsUntrusted:
            String(localized: "The server's certificate isn't trusted. If it uses a private certificate authority, install it and turn on trust in iOS Settings → General → About → Certificate Trust Settings.")
        case .unreadableResponse:
            String(localized: "The server sent a response Orchard can't read.")
        case .missingReadScope:
            String(localized: "The token works, but it needs at least the emis:read scope. Create one with that scope and try again.")
        case .keychain:
            String(localized: "The API token couldn't be updated in Keychain.")
        case .monthPaidOtherwise:
            String(localized: "This month was settled by a prepayment or foreclosure. Change that entry under Payments.")
        }
    }

    var isVersionConflict: Bool {
        if case .conflict(code: "version_conflict", message: _) = self { return true }
        return false
    }

    /// True when this attempt certainly changed nothing on the server.
    var isDefinitiveRejection: Bool {
        switch self {
        case .tlsUntrusted, .unreachable, .unreadableResponse: false
        case .server(let status, _): (400..<500).contains(status) && status != 408
        default: true
        }
    }
}

struct EmilyClient: Sendable {
    /// The most the server returns at once.
    static let pageSize = 200

    private let session: URLSession

    init(session: URLSession = EmilyClient.makeDefaultSession()) {
        self.session = session
    }

    static func makeDefaultSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        config.waitsForConnectivity = false
        config.urlCache = nil
        return URLSession(configuration: config)
    }

    // MARK: - Reading

    func authStatus(_ connection: EmilyConnection) async throws -> EmilyAuthStatus {
        try await send(connection, "GET", "auth/me")
    }

    /// Every EMI, archived ones included.
    func allEMIs(_ connection: EmilyConnection) async throws -> [EmilyEMI] {
        // Pages are cut from a live list, so start over if it changes on the way.
        for _ in 0..<3 {
            if let emis = try await emisInOnePass(connection) { return emis }
        }
        throw EmilyError.unreachable(String(localized: "The EMI list kept changing while it loaded. Try again."))
    }

    private func emisInOnePass(_ connection: EmilyConnection) async throws -> [EmilyEMI]? {
        var emis: [EmilyEMI] = []
        var total: Int?
        while true {
            let page: EmilyEMIPage = try await send(connection, "GET", "emis", query: [
                URLQueryItem(name: "include_archived", value: "true"),
                URLQueryItem(name: "limit", value: String(Self.pageSize)),
                URLQueryItem(name: "offset", value: String(emis.count)),
            ])
            if let total, total != page.total { return nil }
            total = page.total
            emis += page.items
            if emis.count >= page.total {
                return Set(emis.map(\.id)).count == emis.count ? emis : nil
            }
            if page.items.isEmpty { return nil }
        }
    }

    func emi(_ connection: EmilyConnection, id: String) async throws -> EmilyEMI {
        try await send(connection, "GET", "emis/\(id)")
    }

    func accounts(_ connection: EmilyConnection) async throws -> [EmilyAccount] {
        let list: EmilyList<EmilyAccount> = try await send(
            connection, "GET", "accounts",
            query: [URLQueryItem(name: "include_archived", value: "true")]
        )
        return list.items
    }

    func tags(_ connection: EmilyConnection) async throws -> [EmilyTag] {
        let list: EmilyList<EmilyTag> = try await send(connection, "GET", "tags")
        return list.items
    }

    func stats(_ connection: EmilyConnection) async throws -> EmilyStats {
        try await send(connection, "GET", "stats")
    }

    // MARK: - Card resources

    /// The banks, networks and card designs the server offers. Needs `accounts:read`.
    func cardResources(_ connection: EmilyConnection) async throws -> WalletLeakCatalogue {
        try await send(connection, "GET", "resources")
    }

    func cardResourceFile(_ connection: EmilyConnection, path: String) async throws -> Data {
        try await data(connection, "GET", "resources/files/\(path)", expecting: "image/svg+xml")
    }

    // MARK: - Activity and reports

    /// One page of the activity log, newest first.
    func activity(
        _ connection: EmilyConnection,
        type: EmilyActivityType?,
        entityID: String?,
        offset: Int
    ) async throws -> EmilyActivityPage {
        var query = [
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let type { query.append(URLQueryItem(name: "entity_type", value: type.rawValue)) }
        if let entityID { query.append(URLQueryItem(name: "entity_id", value: entityID)) }
        return try await send(connection, "GET", "audit", query: query)
    }

    func exportCSV(
        _ connection: EmilyConnection, _ kind: EmilyExportKind, includeArchived: Bool
    ) async throws -> Data {
        try await data(
            connection, "GET", "export/\(kind.rawValue).csv",
            query: [URLQueryItem(name: "include_archived", value: includeArchived ? "true" : "false")],
            expecting: "text/csv"
        )
    }

    /// Asks what the reminder check would send, without sending anything.
    func previewReminders(_ connection: EmilyConnection) async throws -> EmilyReminderPreview {
        try await send(connection, "POST", "reminders/run", body: encode(EmilyReminderCheck()))
    }

    // MARK: - EMIs

    func createEMI(
        _ connection: EmilyConnection, fields: EmilyEMIFields, idempotencyKey: String
    ) async throws -> EmilyEMI {
        try await send(connection, "POST", "emis", body: encode(fields), idempotencyKey: idempotencyKey)
    }

    func updateEMI(_ connection: EmilyConnection, id: String, fields: EmilyEMIFields) async throws -> EmilyEMI {
        try await send(connection, "PATCH", "emis/\(id)", body: encode(fields))
    }

    func setEMIArchived(_ connection: EmilyConnection, id: String, archived: Bool) async throws -> EmilyEMI {
        try await send(connection, "POST", "emis/\(id)/\(archived ? "archive" : "restore")")
    }

    func foreclose(
        _ connection: EmilyConnection, id: String, foreclosure: EmilyForeclosure, idempotencyKey: String
    ) async throws -> EmilyEMI {
        try await send(
            connection, "POST", "emis/\(id)/foreclose",
            body: encode(foreclosure), idempotencyKey: idempotencyKey
        )
    }

    // MARK: - Payments

    func createPayment(
        _ connection: EmilyConnection, emiID: String, payment: EmilyNewPayment, idempotencyKey: String
    ) async throws -> EmilyPayment {
        try await send(
            connection, "POST", "emis/\(emiID)/payments",
            body: encode(payment), idempotencyKey: idempotencyKey
        )
    }

    func createPayments(
        _ connection: EmilyConnection, _ payment: EmilyBulkPayment, idempotencyKey: String
    ) async throws -> EmilyBulkResult {
        try await send(
            connection, "POST", "payments/bulk",
            body: encode(payment), idempotencyKey: idempotencyKey
        )
    }

    func updatePayment(
        _ connection: EmilyConnection, id: String, edit: EmilyPaymentEdit
    ) async throws -> EmilyPayment {
        try await send(connection, "PATCH", "payments/\(id)", body: encode(edit))
    }

    func deletePayment(_ connection: EmilyConnection, id: String) async throws {
        _ = try await data(connection, "DELETE", "payments/\(id)")
    }

    // MARK: - Accounts and tags

    func createAccount(_ connection: EmilyConnection, fields: EmilyAccountFields) async throws -> EmilyAccount {
        try await send(connection, "POST", "accounts", body: encode(fields))
    }

    func updateAccount(
        _ connection: EmilyConnection, id: String, fields: EmilyAccountFields
    ) async throws -> EmilyAccount {
        try await send(connection, "PATCH", "accounts/\(id)", body: encode(fields))
    }

    func setAccountArchived(_ connection: EmilyConnection, id: String, archived: Bool) async throws -> EmilyAccount {
        try await send(connection, "POST", "accounts/\(id)/\(archived ? "archive" : "restore")")
    }

    func createTag(_ connection: EmilyConnection, tag: EmilyNewTag) async throws -> EmilyTag {
        try await send(connection, "POST", "tags", body: encode(tag))
    }

    func deleteTag(_ connection: EmilyConnection, id: String) async throws {
        _ = try await data(connection, "DELETE", "tags/\(id)")
    }

    // MARK: - Transport

    private func encode(_ body: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(body)
    }

    private func send<T: Decodable>(
        _ connection: EmilyConnection,
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        idempotencyKey: String? = nil
    ) async throws -> T {
        let data = try await self.data(
            connection, method, path, query: query, body: body, idempotencyKey: idempotencyKey
        )
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw EmilyError.unreadableResponse
        }
    }

    private func data(
        _ connection: EmilyConnection,
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        idempotencyKey: String? = nil,
        expecting mimeType: String? = nil
    ) async throws -> Data {
        var url = connection.baseURL.appending(path: "api/v1/\(path)")
        if !query.isEmpty {
            url.append(queryItems: query)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(connection.apiToken)", forHTTPHeaderField: "Authorization")
        request.setValue(mimeType ?? "application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let idempotencyKey {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }

        let result: (data: Data, response: URLResponse)
        do {
            result = try await session.data(for: request)
        } catch let error as URLError {
            throw Self.error(for: error)
        } catch {
            throw EmilyError.unreachable(error.localizedDescription)
        }
        guard let http = result.response as? HTTPURLResponse else {
            throw EmilyError.unreadableResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw Self.error(status: http.statusCode, data: result.data)
        }
        // Keeps a proxy's web page from passing for the file.
        if let mimeType, http.mimeType != mimeType {
            throw EmilyError.unreadableResponse
        }
        return result.data
    }

    private static func error(for error: URLError) -> EmilyError {
        switch error.code {
        case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .secureConnectionFailed:
            .tlsUntrusted
        case .timedOut:
            .unreachable(String(localized: "The server took too long to answer. Check your network or VPN."))
        case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost:
            .unreachable(String(localized: "Couldn't reach the Emily server. Check your network or VPN."))
        default:
            .unreachable(error.localizedDescription)
        }
    }

    private static func error(status: Int, data: Data) -> EmilyError {
        let body = try? JSONDecoder().decode(EmilyErrorBody.self, from: data)
        var message = body?.message ?? String(localized: "The server returned HTTP \(status).")
        if let fields = body?.fields, !fields.isEmpty {
            message = fields.sorted { $0.key < $1.key }
                .map { field in
                    let name = field.key
                        .replacingOccurrences(of: "_paise", with: "")
                        .replacingOccurrences(of: "_", with: " ")
                    return "\(name): \(field.value)"
                }
                .joined(separator: "\n")
        }
        switch status {
        case 401: return .unauthorized(message)
        case 403: return .forbidden(message)
        case 404: return .notFound(message)
        case 409: return .conflict(code: body?.code ?? "", message: message)
        case 400, 422: return .rejected(message)
        default: return .server(status: status, message: message)
        }
    }
}
