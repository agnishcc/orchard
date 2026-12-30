import Foundation
import Observation

/// The latest readings from the AI Usage server. Nothing is kept on the device.
@MainActor
@Observable
final class AIUsageStore {
    static let shared = AIUsageStore()

    private(set) var report: AIUsageReport?
    private(set) var errorMessage: String?
    /// True while the server asks the providers, because the user asked it to.
    private(set) var isChecking = false
    private(set) var isLoading = false
    /// Nil until the server has said what the token may do.
    private(set) var scopes: [String]?

    @ObservationIgnored
    private var lastLoadedAt: Date?

    @ObservationIgnored
    private let settings: AIUsageSettings

    @ObservationIgnored
    private let client: AIUsageClient

    /// How often, and how many times, to ask whether a check has finished.
    @ObservationIgnored
    private let pollInterval: Duration

    @ObservationIgnored
    private let pollLimit: Int

    init(
        settings: AIUsageSettings = .shared,
        client: AIUsageClient = AIUsageClient(),
        pollInterval: Duration = .seconds(1.5),
        pollLimit: Int = 40
    ) {
        self.settings = settings
        self.client = client
        self.pollInterval = pollInterval
        self.pollLimit = pollLimit
    }

    var providers: [AIUsageProvider] { report?.providers ?? [] }

    var canCheck: Bool {
        scopes?.contains(AIUsageAuth.refresh) ?? true
    }

    // MARK: - Loading

    func loadIfStale(now: Date = .now) async {
        guard !isLoading, !isChecking else { return }
        if let lastLoadedAt, now.timeIntervalSince(lastLoadedAt) < 60 { return }
        await load()
    }

    /// Gets the server's latest readings. It doesn't ask the providers.
    func load() async {
        guard let connection = settings.resolveConnection() else { return }
        isLoading = true
        defer { isLoading = false }
        await run(connection) {
            if self.scopes == nil {
                let auth = try await self.client.auth(connection)
                guard self.isCurrent(connection) else { return }
                self.scopes = auth.scopes
            }
            try await self.fetch(connection)
        }
    }

    /// Has the server ask every provider now, and waits for the answers.
    func check() async {
        guard !isChecking else { return }
        guard canCheck else { return await load() }
        guard let connection = settings.resolveConnection() else { return }
        isChecking = true
        defer { isChecking = false }
        await run(connection) {
            do {
                try await self.client.startCheck(connection)
            } catch AIUsageError.justChecked {
                return try await self.fetch(connection)
            }
            for _ in 0..<self.pollLimit {
                try await self.fetch(connection)
                guard self.isCurrent(connection), self.report?.refreshInFlight == true else { return }
                try await Task.sleep(for: self.pollInterval)
            }
            throw AIUsageError.checkTimedOut
        }
    }

    func series(provider: String, range: AIUsageRange, now: Date = .now) async throws -> [AIUsageSeries] {
        guard let connection = settings.resolveConnection() else { throw AIUsageError.notConfigured }
        let points = try await client.history(
            connection, provider: provider, since: now.addingTimeInterval(-range.duration)
        )
        return AIUsageSeries.group(points)
    }

    /// Runs in its own task, so SwiftUI cancelling a pull to refresh doesn't stop it.
    private func run(_ connection: AIUsageConnection, _ work: @escaping @MainActor () async throws -> Void) async {
        await Task {
            do {
                try await work()
                if isCurrent(connection) { errorMessage = nil }
            } catch {
                if isCurrent(connection) { errorMessage = error.localizedDescription }
            }
        }.value
    }

    private func fetch(_ connection: AIUsageConnection) async throws {
        let loaded = try await client.usage(connection)
        guard isCurrent(connection) else { return }
        report = loaded
        lastLoadedAt = .now
    }

    /// False once the user has connected elsewhere or disconnected.
    private func isCurrent(_ connection: AIUsageConnection) -> Bool {
        settings.connection == connection
    }

    // MARK: - Connection

    /// Checks the address and token, then saves them.
    func connect(address: String, token: String) async throws {
        guard let url = EmilyAddress.parse(address) else { throw AIUsageError.invalidURL }
        let candidate = AIUsageConnection(
            baseURL: url, apiToken: token.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let auth = try await client.auth(candidate)
        guard auth.scopes.contains(AIUsageAuth.read) else { throw AIUsageError.missingReadScope }
        try replaceConnection(with: candidate)
        scopes = auth.scopes
        await load()
    }

    func disconnect() throws {
        try replaceConnection(with: nil)
    }

    private func replaceConnection(with connection: AIUsageConnection?) throws {
        guard settings.setConnection(connection) else { throw AIUsageError.keychain }
        report = nil
        errorMessage = nil
        scopes = nil
        lastLoadedAt = nil
    }
}
