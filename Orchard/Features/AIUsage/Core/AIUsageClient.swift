import Foundation

enum AIUsageError: LocalizedError, Equatable, Sendable {
    case notConfigured
    case invalidURL
    case unauthorized(String)
    case forbidden(String)
    case missingReadScope
    /// Someone just asked for a check. Not a failure: the numbers are that fresh.
    case justChecked
    case server(String)
    case tlsUntrusted
    case unreachable(String)
    case unreadableResponse
    case keychain
    case checkTimedOut

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            String(localized: "AI Usage isn't connected to a server.")
        case .invalidURL:
            String(localized: "Enter a valid server address, for example https://ai-usage.example.com.")
        case .unauthorized(let message):
            String(localized: "The server rejected the API token: \(message)")
        case .forbidden(let message):
            String(localized: "The API token isn't allowed to do this: \(message)")
        case .missingReadScope:
            String(localized: "The token works, but it needs the usage:read scope. Create one with that scope and try again.")
        case .justChecked:
            String(localized: "The server checked moments ago.")
        case .server(let message), .unreachable(let message):
            message
        case .tlsUntrusted:
            String(localized: "The server's certificate isn't trusted. If it uses a private certificate authority, install it and turn on trust in iOS Settings → General → About → Certificate Trust Settings.")
        case .unreadableResponse:
            String(localized: "The server sent a response Orchard can't read.")
        case .keychain:
            String(localized: "The API token couldn't be updated in Keychain.")
        case .checkTimedOut:
            String(localized: "The server is still checking. Pull down in a moment to see the result.")
        }
    }
}

struct AIUsageClient: Sendable {
    /// The most points the server returns at once.
    static let historyPageSize = 1_000

    private struct Failure: Decodable {
        let message: String
    }

    private struct Accepted: Decodable {}

    private let session: URLSession

    init(session: URLSession = AIUsageClient.makeDefaultSession()) {
        self.session = session
    }

    static func makeDefaultSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        config.urlCache = nil
        return URLSession(configuration: config)
    }

    func auth(_ connection: AIUsageConnection) async throws -> AIUsageAuth {
        try await send(connection, "GET", "auth/me")
    }

    func usage(_ connection: AIUsageConnection) async throws -> AIUsageReport {
        try await send(connection, "GET", "usage")
    }

    /// Asks the server to check every provider now. It answers before they finish.
    func startCheck(_ connection: AIUsageConnection) async throws {
        let _: Accepted = try await send(connection, "POST", "refresh")
    }

    /// Every point for a provider since `start`, oldest first.
    func history(_ connection: AIUsageConnection, provider: String, since start: Date) async throws -> [AIUsagePoint] {
        var points: [AIUsagePoint] = []
        var seen: Set<Int64> = []
        var cursor = AIUsageTime.text(start)
        while true {
            let page: AIUsageHistoryPage = try await send(connection, "GET", "history", query: [
                URLQueryItem(name: "provider", value: provider),
                URLQueryItem(name: "since", value: cursor),
                URLQueryItem(name: "limit", value: String(Self.historyPageSize)),
            ])
            // Pages overlap, because `since` includes the moment it names.
            let new = page.points.filter { seen.insert($0.id).inserted }
            points += new
            guard page.points.count >= Self.historyPageSize, let last = new.last else { return points }
            cursor = last.recordedAt
        }
    }

    // MARK: - Cost and tokens

    func summary(_ connection: AIUsageConnection, in interval: DateInterval) async throws -> AIUsageSummary {
        try await send(connection, "GET", "token-usage/summary", query: Self.query(interval))
    }

    /// What each provider used in each hour, oldest first. Hours with nothing are left out.
    func hours(_ connection: AIUsageConnection, in interval: DateInterval) async throws -> [AIUsageHour] {
        let result: AIUsageHours = try await send(connection, "GET", "token-usage/timeseries", query: Self.query(interval) + [
            URLQueryItem(name: "bucket", value: "hour"),
            URLQueryItem(name: "group_by", value: "provider"),
        ])
        return result.points
    }

    func costliestSessions(
        _ connection: AIUsageConnection, in interval: DateInterval, limit: Int
    ) async throws -> [AIUsageSession] {
        let result: AIUsageSessions = try await send(connection, "GET", "token-usage/sessions", query: Self.query(interval) + [
            URLQueryItem(name: "sort", value: "cost"),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
        return result.sessions
    }

    /// The computers that send their usage to the server.
    func machines(_ connection: AIUsageConnection) async throws -> [AIUsageMachine] {
        let result: AIUsageMachines = try await send(connection, "GET", "token-usage/hosts")
        return result.hosts
    }

    private static func query(_ interval: DateInterval) -> [URLQueryItem] {
        [
            URLQueryItem(name: "since", value: AIUsageTime.text(interval.start)),
            URLQueryItem(name: "until", value: AIUsageTime.text(interval.end)),
        ]
    }

    // MARK: - Transport

    private func send<T: Decodable>(
        _ connection: AIUsageConnection, _ method: String, _ path: String, query: [URLQueryItem] = []
    ) async throws -> T {
        var url = connection.baseURL.appending(path: "api/v1/\(path)")
        if !query.isEmpty {
            url.append(queryItems: query)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(connection.apiToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let result: (data: Data, response: URLResponse)
        do {
            result = try await session.data(for: request)
        } catch let error as URLError {
            throw Self.error(for: error)
        } catch {
            throw AIUsageError.unreachable(error.localizedDescription)
        }
        guard let http = result.response as? HTTPURLResponse else {
            throw AIUsageError.unreadableResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw Self.error(status: http.statusCode, data: result.data)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(T.self, from: result.data)
        } catch {
            throw AIUsageError.unreadableResponse
        }
    }

    private static func error(for error: URLError) -> any Error {
        switch error.code {
        case .cancelled:
            CancellationError()
        case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .secureConnectionFailed:
            AIUsageError.tlsUntrusted
        case .timedOut:
            AIUsageError.unreachable(String(localized: "The server took too long to answer. Check your network or VPN."))
        case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost:
            AIUsageError.unreachable(String(localized: "Couldn't reach the AI Usage server. Check your network or VPN."))
        default:
            AIUsageError.unreachable(error.localizedDescription)
        }
    }

    private static func error(status: Int, data: Data) -> AIUsageError {
        let message = (try? JSONDecoder().decode(Failure.self, from: data))?.message
            ?? String(localized: "The server answered with status \(status).")
        return switch status {
        case 401: .unauthorized(message)
        case 403: .forbidden(message)
        case 429: .justChecked
        default: .server(message)
        }
    }
}
