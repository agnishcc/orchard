import Foundation

/// Combines a channel's waiting messages into one body. Messages are never split.
struct BotQBatcher: Sendable {
    /// Leaves room under the server's 64 KiB limit. A single larger message may
    /// still use the full limit on its own.
    var combinedBodyLimit = 61_440
    var bodyLimit = BotQValidation.maxBodyBytes
    /// The API rejects request bodies over 128 KiB, and JSON escaping adds bytes.
    var requestLimit = 126_976

    struct Plan: Equatable, Sendable {
        /// Oldest waiting messages that fit in one send.
        var included: [BotQOutboxMessage] = []
        var body = ""
        var oversized: [BotQOutboxMessage] = []
    }

    func nextBatch(channel: BotQChannel, sender: String, messages: [BotQOutboxMessage]) -> Plan {
        var plan = Plan()
        for message in messages.sorted(by: Self.isOlder) {
            if isOversized(message, channel: channel, sender: sender) {
                plan.oversized.append(message)
                continue
            }
            let candidate = plan.included + [message]
            let body = Self.render(channel: channel, sender: sender, messages: candidate)
            let limit = candidate.count == 1 ? bodyLimit : combinedBodyLimit
            guard fits(body, limit: limit) else { break }
            plan.included = candidate
            plan.body = body
        }
        return plan
    }

    func isOversized(_ message: BotQOutboxMessage, channel: BotQChannel, sender: String) -> Bool {
        !fits(Self.render(channel: channel, sender: sender, messages: [message]), limit: bodyLimit)
    }

    static func isOlder(_ lhs: BotQOutboxMessage, _ rhs: BotQOutboxMessage) -> Bool {
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt < rhs.createdAt
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    static func render(channel: BotQChannel, sender: String, messages: [BotQOutboxMessage]) -> String {
        let count = messages.count == 1 ? "1 message" : "\(messages.count) messages"
        var sections = ["# \(channel.name) (\(count))\n_From: `\(sender)` · To: `\(channel.botID)`_"]
        for (offset, message) in messages.enumerated() {
            sections.append("### \(offset + 1) · \(message.createdAt.formatted(.iso8601))\n\(message.text)")
        }
        return sections.joined(separator: "\n\n---\n\n")
    }

    private func fits(_ body: String, limit: Int) -> Bool {
        guard body.utf8.count <= limit, let encoded = try? JSONEncoder().encode(body) else {
            return false
        }
        // The other fields are short; 1 KiB covers them.
        return encoded.count + 1_024 <= requestLimit
    }
}
