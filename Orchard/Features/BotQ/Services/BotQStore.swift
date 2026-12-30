import Foundation
import Observation

enum BotQConnectionHealth: Equatable, Sendable {
    case notConfigured
    case checking
    case connected(BotQStatusResponse)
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

@MainActor
@Observable
final class BotQStore {
    static let shared = BotQStore()

    private(set) var connectionHealth: BotQConnectionHealth = .notConfigured
    private(set) var profiles: [BotQProfile] = []
    private(set) var isRefreshingProfiles = false
    private(set) var lastRefreshedAt: Date?
    private(set) var lastFetchAttemptAt: Date?
    private(set) var homeErrorMessage: String?

    private(set) var messagesByInbox: [String: [BotQMessage]] = [:]
    private(set) var loadingInboxes: Set<String> = []
    private(set) var inboxErrors: [String: String] = [:]

    let avatarLoader: BotQAvatarLoader

    @ObservationIgnored
    private let settings: BotQSettings

    @ObservationIgnored
    private let client: BotQClient

    @ObservationIgnored
    private let bots: BotQBotStore

    @ObservationIgnored
    private let channels: BotQChannelStore

    @ObservationIgnored
    let autoFetchIntervalSeconds: TimeInterval

    @ObservationIgnored
    private var hasCompletedInitialLoad = false

    @ObservationIgnored
    private var activeInboxProfileID: String?

    @ObservationIgnored
    private var activeInboxFilter: BotQInboxFilter = .all

    init(
        settings: BotQSettings = .shared,
        client: BotQClient = BotQClient(),
        avatarLoader: BotQAvatarLoader? = nil,
        bots: BotQBotStore = .shared,
        channels: BotQChannelStore = .shared,
        autoFetchIntervalSeconds: TimeInterval = 300
    ) {
        self.settings = settings
        self.client = client
        self.avatarLoader = avatarLoader ?? BotQAvatarLoader(client: client)
        self.bots = bots
        self.channels = channels
        self.autoFetchIntervalSeconds = max(1, autoFetchIntervalSeconds)
        self.connectionHealth = settings.connection == nil ? .notConfigured : .checking
    }

    /// Bots on the server that haven't been added to the app.
    var botsNotAdded: [BotQProfile] {
        profiles.filter { !bots.contains($0.id) }
    }

    /// The server's current type for a bot, or the last one seen.
    func botType(of bot: BotQBot) -> BotQBotType {
        profile(for: bot.id)?.botType ?? bot.type
    }

    func profile(for id: String) -> BotQProfile? {
        profiles.first { $0.id == id }
    }

    func messages(for inbox: String) -> [BotQMessage] {
        messagesByInbox[inbox] ?? []
    }

    func isLoadingInbox(_ inbox: String) -> Bool {
        loadingInboxes.contains(inbox)
    }

    func inboxError(for inbox: String) -> String? {
        inboxErrors[inbox]
    }

    func setActiveInbox(profileID: String?, filter: BotQInboxFilter = .all) {
        activeInboxProfileID = profileID
        activeInboxFilter = filter
    }

    func refreshOnFirstOpenIfNeeded() async {
        guard !hasCompletedInitialLoad else { return }
        hasCompletedInitialLoad = true
        await refreshHome(forceAvatars: false)
    }

    func manualRefresh() async {
        await refreshHome(forceAvatars: true)
        if let activeInboxProfileID {
            await refreshInbox(profileID: activeInboxProfileID, filter: activeInboxFilter)
        }
    }

    func performForegroundAutoFetch() async {
        guard settings.resolveConnection() != nil else { return }
        if settings.autoSyncChannels && channels.waitingCount > 0 {
            _ = await channels.sync()
        }
        await refreshHome(forceAvatars: false)
        if let activeProfileID = activeInboxProfileID {
            await refreshInbox(profileID: activeProfileID, filter: activeInboxFilter)
        }
    }

    func nextAutoFetchDelaySeconds(now: Date = .now) -> TimeInterval {
        guard hasCompletedInitialLoad, let anchor = lastFetchAttemptAt ?? lastRefreshedAt else {
            return autoFetchIntervalSeconds
        }
        let elapsed = now.timeIntervalSince(anchor)
        if elapsed >= autoFetchIntervalSeconds {
            return 0
        }
        return max(1, autoFetchIntervalSeconds - elapsed)
    }

    func refreshIfStaleOnForegroundReturn(now: Date = .now) async {
        guard hasCompletedInitialLoad, settings.resolveConnection() != nil else { return }
        if nextAutoFetchDelaySeconds(now: now) <= 0 {
            await performForegroundAutoFetch()
        }
    }

    func refreshHome(forceAvatars: Bool = false) async {
        guard let connection = settings.resolveConnection() else {
            connectionHealth = .notConfigured
            profiles = []
            messagesByInbox = [:]
            inboxErrors = [:]
            homeErrorMessage = nil
            lastRefreshedAt = nil
            avatarLoader.clearAll()
            return
        }

        if isRefreshingProfiles { return }
        isRefreshingProfiles = true
        lastFetchAttemptAt = .now
        if !connectionHealth.isConnected {
            connectionHealth = .checking
        }
        defer { isRefreshingProfiles = false }

        do {
            async let statusTask = client.fetchStatus(connection: connection)
            async let profilesTask = client.fetchProfiles(connection: connection)
            let (status, fetchedProfiles) = try await (statusTask, profilesTask)

            profiles = fetchedProfiles
            bots.reconcile(with: fetchedProfiles)
            connectionHealth = .connected(status)
            homeErrorMessage = nil
            lastRefreshedAt = .now

            await loadAvatars(for: fetchedProfiles, connection: connection, forceRefresh: forceAvatars)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            connectionHealth = .failed(message)
            homeErrorMessage = message
        }
    }

    func testConnection() async {
        guard let connection = settings.resolveConnection() else {
            connectionHealth = .notConfigured
            return
        }
        connectionHealth = .checking
        do {
            let status = try await client.fetchStatus(connection: connection)
            connectionHealth = .connected(status)
            homeErrorMessage = nil
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            connectionHealth = .failed(message)
        }
    }

    func verifyAndSaveConnection(address: String, token: String) async throws -> BotQStatusResponse {
        guard let url = BotQAddress.parse(address) else {
            throw BotQError.invalidURL
        }
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            throw BotQError.unauthorized
        }
        let candidate = BotQConnection(baseURL: url, apiToken: trimmedToken)
        let status = try await client.fetchStatus(connection: candidate)
        guard settings.saveConnection(address: url.absoluteString, token: trimmedToken) else {
            throw BotQError.unreachable(String(localized: "Couldn't save the API token in Keychain."))
        }
        avatarLoader.clearAll()
        messagesByInbox = [:]
        inboxErrors = [:]
        connectionHealth = .connected(status)
        homeErrorMessage = nil
        hasCompletedInitialLoad = true
        await refreshHome(forceAvatars: true)
        return status
    }

    @discardableResult
    func disconnect() -> Bool {
        guard settings.disconnect() else { return false }
        connectionHealth = .notConfigured
        profiles = []
        messagesByInbox = [:]
        inboxErrors = [:]
        homeErrorMessage = nil
        lastRefreshedAt = nil
        lastFetchAttemptAt = nil
        hasCompletedInitialLoad = false
        avatarLoader.clearAll()
        return true
    }

    func refreshInbox(profileID: String, filter: BotQInboxFilter = .all) async {
        guard let connection = settings.resolveConnection() else {
            inboxErrors[profileID] = BotQError.notConfigured.errorDescription
            return
        }
        loadingInboxes.insert(profileID)
        defer { loadingInboxes.remove(profileID) }

        do {
            let response = try await client.fetchMessages(
                connection: connection,
                profileID: profileID,
                filter: filter
            )
            messagesByInbox[profileID] = response.messages
            inboxErrors.removeValue(forKey: profileID)
            if let updatedCounts = response.counts {
                updateProfileCounts(profileID: profileID, counts: updatedCounts, latestTimestamp: response.messages.first?.createdAt)
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            inboxErrors[profileID] = message
        }
    }

    func sendMessage(
        to profileID: String,
        from sender: String,
        body: String,
        kind: String,
        priority: Int,
        thread: String?,
        idempotencyKey: String
    ) async throws -> BotQMessage {
        guard let connection = settings.resolveConnection() else {
            throw BotQError.notConfigured
        }
        let normalizedThread = thread?.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = BotQSendMessageRequest(
            from: BotQValidation.normalizeIdentifier(sender),
            body: body,
            kind: BotQValidation.normalizeIdentifier(kind),
            priority: priority,
            thread: (normalizedThread?.isEmpty == false) ? normalizedThread : nil,
            replyTo: nil,
            idempotencyKey: idempotencyKey
        )
        let response = try await client.sendMessage(
            connection: connection,
            profileID: profileID,
            payload: payload
        )
        let created = response.message
        var list = messagesByInbox[profileID] ?? []
        list.removeAll { $0.id == created.id }
        list.insert(created, at: 0)
        messagesByInbox[profileID] = list

        if let idx = profiles.firstIndex(where: { $0.id == profileID }) {
            let old = profiles[idx].counts
            if !response.deduplicated {
                profiles[idx].counts = BotQInboxCounts(
                    total: old.total + 1,
                    pending: old.pending + (created.parsedStatus == .pending ? 1 : 0),
                    delayed: old.delayed,
                    leased: old.leased,
                    done: old.done,
                    dead: old.dead,
                    expired: old.expired
                )
            }
            profiles[idx].lastMessageAt = max(profiles[idx].lastMessageAt ?? 0, created.createdAt)
        }
        return created
    }

    func markDone(profileID: String, message: BotQMessage) async throws -> BotQMessage {
        guard let connection = settings.resolveConnection() else {
            throw BotQError.notConfigured
        }
        let response = try await client.markDone(
            connection: connection,
            profileID: profileID,
            messageID: message.id
        )
        let updated = response.message
        if var list = messagesByInbox[profileID],
           let index = list.firstIndex(where: { $0.id == updated.id }) {
            list[index] = updated
            messagesByInbox[profileID] = list
        }
        if response.marked, let idx = profiles.firstIndex(where: { $0.id == profileID }) {
            let old = profiles[idx].counts
            let wasPending = message.parsedStatus == .pending
            let wasLeased = message.parsedStatus == .leased
            profiles[idx].counts = BotQInboxCounts(
                total: old.total,
                pending: max(0, old.pending - (wasPending ? 1 : 0)),
                delayed: old.delayed,
                leased: max(0, old.leased - (wasLeased ? 1 : 0)),
                done: old.done + 1,
                dead: old.dead,
                expired: old.expired
            )
        }
        return updated
    }

    func deleteMessage(profileID: String, message: BotQMessage) async throws {
        guard let connection = settings.resolveConnection() else {
            throw BotQError.notConfigured
        }
        _ = try await client.deleteMessage(
            connection: connection,
            profileID: profileID,
            messageID: message.id
        )
        if var list = messagesByInbox[profileID] {
            list.removeAll { $0.id == message.id }
            messagesByInbox[profileID] = list
        }
        if let idx = profiles.firstIndex(where: { $0.id == profileID }) {
            let old = profiles[idx].counts
            let st = message.parsedStatus
            profiles[idx].counts = BotQInboxCounts(
                total: max(0, old.total - 1),
                pending: max(0, old.pending - (st == .pending ? 1 : 0)),
                delayed: old.delayed,
                leased: max(0, old.leased - (st == .leased ? 1 : 0)),
                done: max(0, old.done - (st == .done ? 1 : 0)),
                dead: max(0, old.dead - (st == .dead ? 1 : 0)),
                expired: max(0, old.expired - (st == .expired ? 1 : 0))
            )
        }
    }

    private func updateProfileCounts(profileID: String, counts: BotQInboxCounts, latestTimestamp: Int64?) {
        guard let idx = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        profiles[idx].counts = counts
        if let latestTimestamp {
            profiles[idx].lastMessageAt = max(profiles[idx].lastMessageAt ?? 0, latestTimestamp)
        }
    }

    private func loadAvatars(
        for profiles: [BotQProfile],
        connection: BotQConnection,
        forceRefresh: Bool
    ) async {
        let loader = avatarLoader
        await withTaskGroup(of: Void.self) { group in
            for profile in profiles {
                group.addTask {
                    await loader.loadAvatar(
                        for: profile,
                        connection: connection,
                        forceRefresh: forceRefresh
                    )
                }
            }
        }
    }
}
