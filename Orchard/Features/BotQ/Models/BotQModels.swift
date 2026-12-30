import Foundation

enum BotQAddress {
    static func parse(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme: String
        if trimmed.contains("://") {
            withScheme = trimmed
        } else {
            withScheme = "https://\(trimmed)"
        }
        guard var components = URLComponents(string: withScheme),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        components.scheme = scheme
        components.query = nil
        components.fragment = nil
        if components.path == "/" {
            components.path = ""
        } else if components.path.hasSuffix("/") {
            components.path = String(components.path.dropLast())
        }
        return components.url
    }
}

enum BotQValidation {
    static let maxBodyBytes = 65_536

    static func normalizeIdentifier(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isValidName(_ raw: String) -> Bool {
        let s = normalizeIdentifier(raw)
        let bytes = Array(s.utf8)
        guard (1...64).contains(bytes.count) else { return false }
        let first = bytes[0]
        guard (first >= 97 && first <= 122) || (first >= 48 && first <= 57) else { return false }
        return bytes.allSatisfy { b in
            (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 95 || b == 45
        }
    }

    static func isValidKind(_ raw: String) -> Bool {
        let s = normalizeIdentifier(raw)
        let bytes = Array(s.utf8)
        guard (1...32).contains(bytes.count) else { return false }
        return bytes.allSatisfy { b in
            (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 95 || b == 45
        }
    }

    static func isValidThread(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let bytes = Array(trimmed.utf8)
        guard bytes.count <= 128 else { return false }
        return bytes.allSatisfy { $0 >= 33 && $0 <= 126 }
    }
}

struct BotQConnection: Equatable, Sendable {
    let baseURL: URL
    let apiToken: String

    var displayHost: String {
        baseURL.host() ?? baseURL.absoluteString
    }
}

struct BotQInboxCounts: Codable, Equatable, Hashable, Sendable {
    let total: Int
    let pending: Int
    let delayed: Int
    let leased: Int
    let done: Int
    let dead: Int
    let expired: Int

    static let zero = BotQInboxCounts(
        total: 0,
        pending: 0,
        delayed: 0,
        leased: 0,
        done: 0,
        dead: 0,
        expired: 0
    )
}

/// Where a bot comes from. Unregistered inboxes hold messages, but the server
/// doesn't recognise their owner, so it refuses to send to them.
enum BotQBotType: String, Codable, Sendable {
    case hermes
    case external
    case unregistered
}

/// A bot as the server reports it.
struct BotQProfile: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: String
    var botType: BotQBotType = .hermes
    let displayName: String
    let isDefault: Bool
    let model: String?
    let accentColorHex: String?
    let hasAvatar: Bool
    let avatarETag: String?
    let hasBotInbox: Bool
    var counts: BotQInboxCounts
    var lastMessageAt: Int64?

    enum CodingKeys: String, CodingKey {
        case id
        case botType = "bot_type"
        case displayName = "display_name"
        case isDefault = "is_default"
        case model
        case accentColorHex = "accent_color"
        case hasAvatar = "has_avatar"
        case avatarETag = "avatar_etag"
        case hasBotInbox = "has_bot_inbox"
        case counts
        case lastMessageAt = "last_message_at"
    }

    var lastMessageDate: Date? {
        guard let lastMessageAt, lastMessageAt > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(lastMessageAt))
    }
}

extension BotQProfile {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        // Servers older than the external-bot update list only Hermes profiles.
        if let rawType = try container.decodeIfPresent(String.self, forKey: .botType) {
            botType = BotQBotType(rawValue: rawType) ?? .unregistered
        } else {
            botType = .hermes
        }
        displayName = try container.decode(String.self, forKey: .displayName)
        isDefault = try container.decode(Bool.self, forKey: .isDefault)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        accentColorHex = try container.decodeIfPresent(String.self, forKey: .accentColorHex)
        hasAvatar = try container.decode(Bool.self, forKey: .hasAvatar)
        avatarETag = try container.decodeIfPresent(String.self, forKey: .avatarETag)
        hasBotInbox = try container.decode(Bool.self, forKey: .hasBotInbox)
        counts = try container.decode(BotQInboxCounts.self, forKey: .counts)
        lastMessageAt = try container.decodeIfPresent(Int64.self, forKey: .lastMessageAt)
    }
}

enum BotQMessageStatus: String, CaseIterable, Codable, Sendable, Identifiable {
    case pending
    case leased
    case done
    case dead
    case expired

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pending: String(localized: "Pending")
        case .leased: String(localized: "In Progress")
        case .done: String(localized: "Done")
        case .dead: String(localized: "Dead Letter")
        case .expired: String(localized: "Expired")
        }
    }

    var isActionable: Bool {
        self == .pending || self == .leased
    }
}

enum BotQInboxFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case pending
    case done
    case dead

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .pending: String(localized: "Pending")
        case .done: String(localized: "Done")
        case .dead: String(localized: "Dead")
        }
    }

    var apiQueryValue: String? {
        switch self {
        case .all: nil
        case .pending: "pending"
        case .done: "done"
        case .dead: "dead"
        }
    }
}

struct BotQMessage: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: Int64
    let inbox: String
    let sender: String
    let kind: String
    let body: String
    let status: String
    let priority: Int
    let attempts: Int
    let maxAttempts: Int
    let createdAt: Int64
    let deliverAt: Int64
    let expiresAt: Int64?
    let takenAt: Int64?
    let claimedBy: String?
    let lastError: String?
    let threadID: String?
    let replyTo: Int64?
    let idempotencyKey: String?

    enum CodingKeys: String, CodingKey {
        case id
        case inbox
        case sender
        case kind
        case body
        case status
        case priority
        case attempts
        case maxAttempts = "max_attempts"
        case createdAt = "created_at"
        case deliverAt = "deliver_at"
        case expiresAt = "expires_at"
        case takenAt = "taken_at"
        case claimedBy = "claimed_by"
        case lastError = "last_error"
        case threadID = "thread_id"
        case replyTo = "reply_to"
        case idempotencyKey = "idempotency_key"
    }

    var parsedStatus: BotQMessageStatus {
        BotQMessageStatus(rawValue: status) ?? .pending
    }

    var createdDate: Date {
        Date(timeIntervalSince1970: TimeInterval(createdAt))
    }

    var takenDate: Date? {
        guard let takenAt, takenAt > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(takenAt))
    }
}

struct BotQStatusResponse: Codable, Equatable, Sendable {
    let ok: Bool
    let service: String
    let version: String
    let dbOK: Bool
    let profileCount: Int
    let totals: BotQInboxCounts
    let lastSendAt: Int64?
    let lastTakeAt: Int64?

    enum CodingKeys: String, CodingKey {
        case ok
        case service
        case version
        case dbOK = "db_ok"
        case profileCount = "profile_count"
        case totals
        case lastSendAt = "last_send_at"
        case lastTakeAt = "last_take_at"
    }
}

struct BotQProfilesResponse: Codable, Sendable {
    let ok: Bool
    let profiles: [BotQProfile]
}

struct BotQMessagesResponse: Codable, Sendable {
    let ok: Bool
    let inbox: String
    let total: Int
    let count: Int
    let counts: BotQInboxCounts?
    let messages: [BotQMessage]
}

struct BotQSendMessageRequest: Codable, Sendable {
    let from: String
    let body: String
    let kind: String
    let priority: Int
    let thread: String?
    let replyTo: Int64?
    let idempotencyKey: String?

    enum CodingKeys: String, CodingKey {
        case from
        case body
        case kind
        case priority
        case thread
        case replyTo = "reply_to"
        case idempotencyKey = "idempotency_key"
    }
}

struct BotQSendMessageResponse: Codable, Sendable {
    let ok: Bool
    let deduplicated: Bool
    let message: BotQMessage
}

struct BotQMarkDoneResponse: Codable, Sendable {
    let ok: Bool
    let marked: Bool
    let message: BotQMessage
}

struct BotQDeleteMessageResponse: Codable, Sendable {
    let ok: Bool
    let deleted: Bool
    let id: Int64
    let inbox: String
}

struct BotQAPIErrorEnvelope: Codable, Sendable {
    let ok: Bool?
    let error: String?
    let message: String?
}
