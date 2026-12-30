import Foundation

enum BotQError: LocalizedError, Equatable, Sendable {
    case notConfigured
    case invalidURL
    case unauthorized
    case notFound(String)
    case badRequest(String)
    case serverError(Int, String)
    case tlsUntrusted
    case unreachable(String)
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return String(localized: "BotQ connection is not configured.")
        case .invalidURL:
            return String(localized: "Enter a valid BotQ server URL (for example https://botq.example.com).")
        case .unauthorized:
            return String(localized: "API token was rejected. Check your BotQ token in Settings.")
        case .notFound(let message):
            return message
        case .badRequest(let message):
            return message
        case .serverError(_, let message):
            return message
        case .tlsUntrusted:
            return String(localized: "TLS certificate isn't trusted. If your server uses a private certificate authority, install and trust it in iOS Settings -> General -> About -> Certificate Trust Settings.")
        case .unreachable(let detail):
            return detail
        case .decodingFailed:
            return String(localized: "Unexpected response from BotQ server.")
        }
    }
}

extension BotQError {
    /// True when this attempt certainly queued nothing: it was never sent, or the
    /// server refused it. Timeouts, dropped connections, 5xx and unreadable replies
    /// may all follow a successful send.
    var isDefinitiveRejection: Bool {
        switch self {
        case .notConfigured, .invalidURL, .unauthorized, .notFound, .badRequest:
            true
        case .serverError(let status, _):
            (400..<500).contains(status) && status != 408
        case .tlsUntrusted, .unreachable, .decodingFailed:
            false
        }
    }

    /// True when every other request would fail the same way.
    var affectsWholeServer: Bool {
        switch self {
        case .notConfigured, .invalidURL, .unauthorized, .tlsUntrusted, .unreachable: true
        case .notFound, .badRequest, .serverError, .decodingFailed: false
        }
    }
}

enum BotQAvatarFetchResult: Sendable {
    case image(Data, etag: String?)
    case notModified
    case notFound
}

struct BotQClient: Sendable {
    private let session: URLSession

    init(session: URLSession = BotQClient.makeDefaultSession()) {
        self.session = session
    }

    static func makeDefaultSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }

    func fetchStatus(connection: BotQConnection) async throws -> BotQStatusResponse {
        let request = try buildRequest(
            connection: connection,
            path: "/v1/status",
            method: "GET"
        )
        return try await performJSON(request)
    }

    func fetchProfiles(connection: BotQConnection) async throws -> [BotQProfile] {
        let request = try buildRequest(
            connection: connection,
            path: "/v1/profiles",
            method: "GET"
        )
        let response: BotQProfilesResponse = try await performJSON(request)
        return response.profiles
    }

    func fetchAvatar(
        connection: BotQConnection,
        profileID: String,
        etag: String? = nil
    ) async throws -> BotQAvatarFetchResult {
        var request = try buildRequest(
            connection: connection,
            path: "/v1/profiles/\(encodedSegment(profileID))/avatar",
            method: "GET"
        )
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, http) = try await execute(request)
        switch http.statusCode {
        case 200:
            let newETag = http.value(forHTTPHeaderField: "ETag")
            return .image(data, etag: newETag)
        case 304:
            return .notModified
        case 404:
            return .notFound
        default:
            throw mapHTTPError(statusCode: http.statusCode, data: data)
        }
    }

    func fetchMessages(
        connection: BotQConnection,
        profileID: String,
        filter: BotQInboxFilter = .all,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> BotQMessagesResponse {
        var query: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let status = filter.apiQueryValue {
            query.append(URLQueryItem(name: "status", value: status))
        }
        let request = try buildRequest(
            connection: connection,
            path: "/v1/profiles/\(encodedSegment(profileID))/messages",
            method: "GET",
            queryItems: query
        )
        return try await performJSON(request)
    }

    func sendMessage(
        connection: BotQConnection,
        profileID: String,
        payload: BotQSendMessageRequest
    ) async throws -> BotQSendMessageResponse {
        var request = try buildRequest(
            connection: connection,
            path: "/v1/profiles/\(encodedSegment(profileID))/messages",
            method: "POST"
        )
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        return try await performJSON(request)
    }

    func markDone(
        connection: BotQConnection,
        profileID: String,
        messageID: Int64
    ) async throws -> BotQMarkDoneResponse {
        let request = try buildRequest(
            connection: connection,
            path: "/v1/profiles/\(encodedSegment(profileID))/messages/\(messageID)/mark-done",
            method: "POST"
        )
        return try await performJSON(request)
    }

    func deleteMessage(
        connection: BotQConnection,
        profileID: String,
        messageID: Int64
    ) async throws -> BotQDeleteMessageResponse {
        let request = try buildRequest(
            connection: connection,
            path: "/v1/profiles/\(encodedSegment(profileID))/messages/\(messageID)",
            method: "DELETE"
        )
        return try await performJSON(request)
    }

    private func encodedSegment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private func buildRequest(
        connection: BotQConnection,
        path: String,
        method: String,
        queryItems: [URLQueryItem] = []
    ) throws -> URLRequest {
        guard var components = URLComponents(url: connection.baseURL, resolvingAgainstBaseURL: false) else {
            throw BotQError.invalidURL
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw BotQError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(connection.apiToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }

    private func performJSON<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, http) = try await execute(request)
        guard (200...299).contains(http.statusCode) else {
            throw mapHTTPError(statusCode: http.statusCode, data: data)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw BotQError.decodingFailed
        }
    }

    private func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw BotQError.unreachable(String(localized: "Invalid network response."))
            }
            return (data, http)
        } catch let error as BotQError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot,
                 .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid,
                 .secureConnectionFailed:
                throw BotQError.tlsUntrusted
            case .timedOut:
                throw BotQError.unreachable(String(localized: "Connection timed out. Check your network or VPN."))
            case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost:
                throw BotQError.unreachable(String(localized: "Couldn't reach BotQ server. Check your network or VPN."))
            default:
                throw BotQError.unreachable(error.localizedDescription)
            }
        } catch {
            throw BotQError.unreachable(error.localizedDescription)
        }
    }

    private func mapHTTPError(statusCode: Int, data: Data) -> BotQError {
        let envelope = try? JSONDecoder().decode(BotQAPIErrorEnvelope.self, from: data)
        let message = envelope?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch statusCode {
        case 401:
            return .unauthorized
        case 400:
            return .badRequest(message ?? String(localized: "Invalid request."))
        case 404:
            return .notFound(message ?? String(localized: "Item not found."))
        default:
            return .serverError(
                statusCode,
                message ?? String(localized: "Server returned HTTP \(statusCode).")
            )
        }
    }
}
