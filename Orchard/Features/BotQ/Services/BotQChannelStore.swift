import Foundation
import Observation

/// Channels, the messages waiting in them, and the sync that sends them.
@MainActor
@Observable
final class BotQChannelStore {
    static let shared = BotQChannelStore(directory: AppGroup.directory(named: "BotQ"))

    /// Nil until the file has been read. Nothing is written before then.
    private var document: BotQChannelsDocument?
    private(set) var storageError: JSONFileError?
    private(set) var isSyncing = false

    @ObservationIgnored
    private let file: JSONFileStore<BotQChannelsDocument>

    @ObservationIgnored
    private let settings: BotQSettings

    @ObservationIgnored
    private let client: BotQClient

    @ObservationIgnored
    private let batcher: BotQBatcher

    @ObservationIgnored
    private var activeSync: Task<BotQSyncSummary, Never>?

    init(
        directory: URL,
        settings: BotQSettings = .shared,
        client: BotQClient = BotQClient(),
        batcher: BotQBatcher = BotQBatcher()
    ) {
        self.file = JSONFileStore(fileURL: directory.appendingPathComponent("channels.json"))
        self.settings = settings
        self.client = client
        self.batcher = batcher
        reload()
    }

    // MARK: - Reading

    var channels: [BotQChannel] {
        (document?.channels ?? []).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    var waitingCount: Int {
        document?.messages.count ?? 0
    }

    var unassignedMessages: [BotQOutboxMessage] {
        messages { $0.channelID == nil }
    }

    func channel(for id: UUID) -> BotQChannel? {
        document?.channels.first { $0.id == id }
    }

    /// Finds a channel by its current name, then by an earlier one.
    func channel(named raw: String) -> BotQChannel? {
        guard let slug = BotQChannel.slug(for: raw) else { return nil }
        let all = document?.channels ?? []
        return all.first { $0.slug == slug } ?? all.first { $0.formerSlugs.contains(slug) }
    }

    func channels(mappedTo botID: String) -> [BotQChannel] {
        channels.filter { $0.botID == botID }
    }

    /// Everything not yet confirmed as sent, oldest first.
    func waitingMessages(in channelID: UUID) -> [BotQOutboxMessage] {
        messages { $0.channelID == channelID }
    }

    /// Sends whose outcome is unknown.
    func unconfirmedBatches(in channelID: UUID) -> [BotQFrozenBatch] {
        (document?.batches ?? []).filter { $0.channelID == channelID }
    }

    func isLocked(_ messageID: UUID) -> Bool {
        document?.isFrozen(messageID) ?? false
    }

    private func messages(where matches: (BotQOutboxMessage) -> Bool) -> [BotQOutboxMessage] {
        (document?.messages ?? []).filter(matches).sorted(by: BotQBatcher.isOlder)
    }

    // MARK: - Storage

    /// Reads the file if it hasn't been read yet.
    func reload() {
        _ = try? loadedDocument()
    }

    @discardableResult
    func loadedDocument() throws -> BotQChannelsDocument {
        if let document { return document }
        do {
            let loaded = try file.load() ?? BotQChannelsDocument()
            document = loaded
            storageError = nil
            return loaded
        } catch {
            storageError = (error as? JSONFileError) ?? .unreadable
            throw error
        }
    }

    /// Starts over with an empty file, keeping the damaged one beside it.
    func setAsideDamagedFile() throws {
        guard storageError == .corrupt else { return }
        try file.setAside()
        reload()
    }

    /// Applies a change only if it can be saved.
    @discardableResult
    private func mutate<T>(_ change: (inout BotQChannelsDocument) throws -> T) throws -> T {
        var updated = try loadedDocument()
        let result = try change(&updated)
        try file.save(updated)
        document = updated
        return result
    }

    // MARK: - Channels

    @discardableResult
    func createChannel(name: String, botID: String) throws -> BotQChannel {
        try mutate { document -> BotQChannel in
            let valid = try Self.validate(name: name, excluding: nil, in: document)
            Self.releaseFormerSlug(valid.slug, in: &document)
            let channel = BotQChannel(name: valid.name, botID: botID)
            document.channels.append(channel)
            return channel
        }
    }

    /// Unsent messages follow the channel to its new bot. An unconfirmed send keeps
    /// its original destination.
    func updateChannel(id: UUID, name: String, botID: String) throws {
        try mutate { document -> Void in
            guard let index = document.channels.firstIndex(where: { $0.id == id }) else {
                throw BotQChannelError.channelNotFound
            }
            let valid = try Self.validate(name: name, excluding: id, in: document)
            let oldSlug = document.channels[index].slug
            Self.releaseFormerSlug(valid.slug, in: &document)
            if oldSlug != valid.slug {
                document.channels[index].formerSlugs.append(oldSlug)
            }
            document.channels[index].name = valid.name
            document.channels[index].botID = botID
        }
    }

    /// Deletes a channel. Its messages are either moved to Unassigned or deleted.
    func deleteChannel(id: UUID, keepingMessages: Bool) throws {
        try mutate { document -> Void in
            guard let channel = document.channels.first(where: { $0.id == id }) else {
                throw BotQChannelError.channelNotFound
            }
            guard !document.batches.contains(where: { $0.channelID == id }) else {
                throw BotQChannelError.channelBusy
            }
            if keepingMessages {
                for index in document.messages.indices where document.messages[index].channelID == id {
                    document.messages[index].channelID = nil
                    document.messages[index].requestedChannel = channel.name
                }
            } else {
                document.messages.removeAll { $0.channelID == id }
            }
            document.channels.removeAll { $0.id == id }
        }
    }

    private static func validate(
        name: String,
        excluding id: UUID?,
        in document: BotQChannelsDocument
    ) throws -> (name: String, slug: String) {
        guard let slug = BotQChannel.slug(for: name) else {
            throw BotQChannelError.invalidName
        }
        if let clash = document.channels.first(where: { $0.id != id && $0.slug == slug }) {
            throw BotQChannelError.duplicateName(clash.name)
        }
        return (name: BotQChannel.cleanName(name), slug: slug)
    }

    /// A name in current use beats the same name in another channel's past.
    private static func releaseFormerSlug(_ slug: String, in document: inout BotQChannelsDocument) {
        for index in document.channels.indices {
            document.channels[index].formerSlugs.removeAll { $0 == slug }
        }
    }

    // MARK: - Messages

    /// Saves a message under a channel name. An unknown name is kept, unassigned.
    @discardableResult
    func add(text: String, channelName: String, createdAt: Date = .now) throws -> BotQOutboxMessage {
        try loadedDocument()
        let match = channel(named: channelName)
        return try add(
            text: text,
            channelID: match?.id,
            requestedChannel: match == nil ? BotQChannel.cleanName(channelName) : nil,
            createdAt: createdAt
        )
    }

    @discardableResult
    func add(
        text: String,
        channelID: UUID?,
        requestedChannel: String? = nil,
        createdAt: Date = .now
    ) throws -> BotQOutboxMessage {
        let message = BotQOutboxMessage(
            text: try Self.validate(text: text),
            channelID: channelID,
            requestedChannel: requestedChannel,
            createdAt: createdAt
        )
        try mutate { document -> Void in
            if let channelID, !document.channels.contains(where: { $0.id == channelID }) {
                throw BotQChannelError.channelNotFound
            }
            document.messages.append(message)
        }
        return message
    }

    func updateMessage(id: UUID, text: String) throws {
        let trimmed = try Self.validate(text: text)
        try mutate { document -> Void in
            guard let index = document.messages.firstIndex(where: { $0.id == id }) else {
                throw BotQChannelError.messageNotFound
            }
            guard !document.isFrozen(id) else { throw BotQChannelError.messageLocked }
            document.messages[index].text = trimmed
            document.messages[index].lastError = nil
        }
    }

    func deleteMessage(id: UUID) throws {
        try mutate { document -> Void in
            guard !document.isFrozen(id) else { throw BotQChannelError.messageLocked }
            document.messages.removeAll { $0.id == id }
        }
    }

    /// Moves unsent messages into a channel.
    func moveMessages(ids: Set<UUID>, to channelID: UUID) throws {
        try mutate { document -> Void in
            guard document.channels.contains(where: { $0.id == channelID }) else {
                throw BotQChannelError.channelNotFound
            }
            for index in document.messages.indices where ids.contains(document.messages[index].id) {
                guard !document.isFrozen(document.messages[index].id) else {
                    throw BotQChannelError.messageLocked
                }
                document.messages[index].channelID = channelID
                document.messages[index].requestedChannel = nil
                document.messages[index].lastError = nil
            }
        }
    }

    func isOversized(_ message: BotQOutboxMessage) -> Bool {
        guard let channelID = message.channelID, let match = channel(for: channelID) else {
            return message.text.utf8.count > BotQValidation.maxBodyBytes
        }
        return batcher.isOversized(message, channel: match, sender: settings.effectiveSender)
    }

    /// Gives up on confirming a send. Its messages can be edited and sent again,
    /// which delivers them twice if the first send did arrive.
    func releaseBatch(id: UUID) throws {
        guard !isSyncing else { throw BotQChannelError.channelBusy }
        try mutate { document -> Void in
            document.batches.removeAll { $0.id == id }
        }
    }

    private static func validate(text: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BotQChannelError.emptyMessage }
        return trimmed
    }

    // MARK: - Sync

    /// Sends waiting messages, for one channel or all of them. Runs one at a time.
    func sync(channelID: UUID? = nil) async -> BotQSyncSummary {
        while let running = activeSync {
            _ = await running.value
        }
        let task = Task<BotQSyncSummary, Never> { @MainActor in
            defer { self.activeSync = nil }
            return await self.performSync(channelID: channelID)
        }
        activeSync = task
        return await task.value
    }

    private func performSync(channelID: UUID?) async -> BotQSyncSummary {
        isSyncing = true
        defer { isSyncing = false }

        var summary = BotQSyncSummary()
        do {
            try loadedDocument()
        } catch {
            summary.errors = [Self.describe(error)]
            return summary
        }

        let targets = channels.filter { channelID == nil || $0.id == channelID }
        let waitingIDs = Set(targets.flatMap { waitingMessages(in: $0.id) }.map(\.id))
        guard !waitingIDs.isEmpty else { return summary }

        guard let connection = settings.resolveConnection() else {
            summary.failedCount = waitingIDs.count
            summary.errors = [Self.describe(BotQError.notConfigured)]
            return summary
        }

        for target in targets {
            do {
                try await syncChannel(target.id, connection: connection)
            } catch {
                let message = Self.describe(error)
                if !summary.errors.contains(message) {
                    summary.errors.append(message)
                }
                if (error as? BotQError)?.affectsWholeServer == true { break }
            }
        }

        let stillWaiting = Set((document?.messages ?? []).map(\.id))
        summary.failedCount = waitingIDs.intersection(stillWaiting).count
        summary.sentCount = waitingIDs.count - summary.failedCount
        return summary
    }

    /// Finishes unconfirmed sends first, then sends the rest. Stops at the first
    /// failure so messages stay in order.
    private func syncChannel(_ channelID: UUID, connection: BotQConnection) async throws {
        for batch in unconfirmedBatches(in: channelID) {
            try await deliver(batch.id, connection: connection)
        }

        var oversizedError: BotQError?
        while let current = channel(for: channelID) {
            let sender = settings.effectiveSender
            let plan = batcher.nextBatch(
                channel: current,
                sender: sender,
                messages: waitingMessages(in: channelID)
            )
            if !plan.oversized.isEmpty && oversizedError == nil {
                let reason = String(localized: "Too long to send. BotQ accepts up to 64 KB per message.")
                oversizedError = .badRequest(reason)
                try mark(plan.oversized.map(\.id), error: reason)
            }
            guard !plan.included.isEmpty else { break }

            let batch = BotQFrozenBatch(
                id: UUID(),
                channelID: channelID,
                botID: current.botID,
                sender: sender,
                kind: current.slug,
                body: plan.body,
                messageIDs: plan.included.map(\.id)
            )
            try mutate { document -> Void in
                document.batches.append(batch)
            }
            try await deliver(batch.id, connection: connection)
        }

        if let oversizedError { throw oversizedError }
    }

    private func deliver(_ batchID: UUID, connection: BotQConnection) async throws {
        // Saved before sending: if the app dies mid-send, the batch counts as tried.
        let started = try mutate { document -> BotQFrozenBatch? in
            guard let index = document.batches.firstIndex(where: { $0.id == batchID }) else { return nil }
            document.batches[index].attempts += 1
            return document.batches[index]
        }
        guard let batch = started else { return }

        do {
            _ = try await client.sendMessage(
                connection: connection,
                profileID: batch.botID,
                payload: batch.payload
            )
        } catch {
            let message = Self.describe(error)
            let wasRejected = (error as? BotQError)?.isDefinitiveRejection ?? false
            // A rejection says nothing about earlier attempts, so only a first
            // attempt can be safely undone.
            let canUndo = wasRejected && batch.attempts == 1
            try? mutate { document -> Void in
                if canUndo {
                    document.batches.removeAll { $0.id == batchID }
                    for index in document.messages.indices
                    where batch.messageIDs.contains(document.messages[index].id) {
                        document.messages[index].lastError = message
                    }
                } else if let index = document.batches.firstIndex(where: { $0.id == batchID }) {
                    document.batches[index].lastError = message
                }
            }
            throw error
        }

        // If this save fails, the batch is retried and the server drops the repeat.
        let sentIDs = Set(batch.messageIDs)
        try mutate { document -> Void in
            document.batches.removeAll { $0.id == batchID }
            document.messages.removeAll { sentIDs.contains($0.id) }
        }
    }

    private func mark(_ ids: [UUID], error: String) throws {
        try mutate { document -> Void in
            for index in document.messages.indices where ids.contains(document.messages[index].id) {
                document.messages[index].lastError = error
            }
        }
    }

    private static func describe(_ error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
