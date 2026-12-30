import Foundation

/// A named route to a bot. Channels exist only in the app; the server sees the
/// slug as the message's `kind`.
struct BotQChannel: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var name: String
    var botID: String
    /// Slugs of earlier names, so a Shortcut set up before a rename still works.
    var formerSlugs: [String]

    init(id: UUID = UUID(), name: String, botID: String, formerSlugs: [String] = []) {
        self.id = id
        self.name = name
        self.botID = botID
        self.formerSlugs = formerSlugs
    }

    var slug: String {
        Self.slug(for: name) ?? "channel"
    }

    static func cleanName(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Lowercase ASCII letters, digits, `_` and single dashes, at most 32 bytes.
    /// Nil when nothing usable is left.
    static func slug(for raw: String) -> String? {
        var bytes: [UInt8] = []
        for byte in cleanName(raw).lowercased().utf8 {
            let isWord = (97...122).contains(byte) || (48...57).contains(byte) || byte == 95
            if isWord {
                bytes.append(byte)
            } else if let last = bytes.last, last != 45 {
                bytes.append(45)
            }
        }
        bytes = Array(bytes.prefix(32))
        while bytes.last == 45 {
            bytes.removeLast()
        }
        return bytes.isEmpty ? nil : String(decoding: bytes, as: UTF8.self)
    }
}

/// A message saved on the phone and not yet confirmed by the server.
struct BotQOutboxMessage: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var text: String
    /// Nil while the message is unassigned. Unassigned messages are never sent.
    var channelID: UUID?
    /// The channel name it arrived with, kept while it is unassigned.
    var requestedChannel: String?
    let createdAt: Date
    var lastError: String?

    init(
        id: UUID = UUID(),
        text: String,
        channelID: UUID?,
        requestedChannel: String? = nil,
        createdAt: Date = .now,
        lastError: String? = nil
    ) {
        self.id = id
        self.text = text
        self.channelID = channelID
        self.requestedChannel = requestedChannel
        self.createdAt = createdAt
        self.lastError = lastError
    }
}

/// A send that has been written down exactly as it will go out. If the outcome is
/// unknown it is retried unchanged, so the server can recognise the repeat.
struct BotQFrozenBatch: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let channelID: UUID
    let botID: String
    let sender: String
    let kind: String
    let body: String
    let messageIDs: [UUID]
    /// Sends started, saved before each one. A batch that outlives an attempt may
    /// already be on the server.
    var attempts = 0
    var lastError: String?

    var idempotencyKey: String {
        "channel-\(id.uuidString.lowercased())"
    }

    var payload: BotQSendMessageRequest {
        BotQSendMessageRequest(
            from: sender,
            body: body,
            kind: kind,
            priority: 0,
            thread: nil,
            replyTo: nil,
            idempotencyKey: idempotencyKey
        )
    }
}

/// Channels and their unsent messages share one file, so changes that touch both
/// are saved together.
struct BotQChannelsDocument: Codable, Equatable, Sendable {
    var channels: [BotQChannel] = []
    var messages: [BotQOutboxMessage] = []
    var batches: [BotQFrozenBatch] = []

    func isFrozen(_ messageID: UUID) -> Bool {
        batches.contains { $0.messageIDs.contains(messageID) }
    }
}

enum BotQChannelError: LocalizedError, Equatable, Sendable {
    case invalidName
    case duplicateName(String)
    case emptyMessage
    case channelNotFound
    case messageNotFound
    case messageLocked
    case channelBusy

    var errorDescription: String? {
        switch self {
        case .invalidName:
            String(localized: "Use at least one letter (a–z) or digit in the channel name.")
        case .duplicateName(let name):
            String(localized: "That name is too close to your channel “\(name)”.")
        case .emptyMessage:
            String(localized: "The message is empty.")
        case .channelNotFound:
            String(localized: "That channel no longer exists.")
        case .messageNotFound:
            String(localized: "That message is no longer waiting.")
        case .messageLocked:
            String(localized: "This message may already have been sent. Sync the channel to finish sending it.")
        case .channelBusy:
            String(localized: "This channel has a send that hasn't been confirmed. Sync it first.")
        }
    }
}

struct BotQSyncSummary: Equatable, Sendable {
    var sentCount = 0
    var failedCount = 0
    var errors: [String] = []

    var hadFailures: Bool {
        failedCount > 0 || !errors.isEmpty
    }

    var text: String {
        if sentCount == 0 && failedCount == 0 {
            return errors.first ?? String(localized: "No messages waiting.")
        }
        var parts: [String] = []
        if sentCount == 1 {
            parts.append(String(localized: "Sent 1 message."))
        } else if sentCount > 1 {
            parts.append(String(localized: "Sent \(sentCount) messages."))
        }
        if failedCount == 1 {
            parts.append(String(localized: "1 message not sent."))
        } else if failedCount > 1 {
            parts.append(String(localized: "\(failedCount) messages not sent."))
        }
        if let firstError = errors.first {
            parts.append(firstError)
        }
        return parts.joined(separator: " ")
    }
}
