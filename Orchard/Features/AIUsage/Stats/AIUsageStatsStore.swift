import Foundation
import Observation

/// Cost and token stats from the AI Usage server. Nothing is kept on the device.
@MainActor
@Observable
final class AIUsageStatsStore {
    static let shared = AIUsageStatsStore()

    /// Shared by the Cost and Tokens tabs, so switching between them keeps it.
    var period: AIUsagePeriod = .week

    private var loaded: [AIUsagePeriod: AIUsageStats] = [:]
    private var errors: [AIUsagePeriod: String] = [:]
    /// Where `loaded` and `errors` came from.
    private var source: AIUsageConnection?

    @ObservationIgnored
    private var loadedAt: [AIUsagePeriod: Date] = [:]

    @ObservationIgnored
    private var loading: Set<AIUsagePeriod> = []

    @ObservationIgnored
    private let settings: AIUsageSettings

    @ObservationIgnored
    private let client: AIUsageClient

    @ObservationIgnored
    private let calendar: Calendar

    init(
        settings: AIUsageSettings = .shared,
        client: AIUsageClient = AIUsageClient(),
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.settings = settings
        self.client = client
        self.calendar = calendar
    }

    /// The chosen period's stats, or nil until they load.
    var stats: AIUsageStats? {
        source == settings.connection ? loaded[period] : nil
    }

    var errorMessage: String? {
        source == settings.connection ? errors[period] : nil
    }

    func loadIfStale(now: Date = .now) async {
        if source == settings.connection, let last = loadedAt[period], now.timeIntervalSince(last) < 60 { return }
        await load(now: now)
    }

    /// Runs in its own task, so SwiftUI cancelling a pull to refresh doesn't stop it.
    func load(now: Date = .now) async {
        guard let connection = settings.resolveConnection() else { return }
        if source != connection {
            loaded = [:]
            errors = [:]
            loadedAt = [:]
            loading = []
            source = connection
        }
        let period = self.period
        guard loading.insert(period).inserted else { return }
        await Task {
            let result: Result<AIUsageStats, any Error>
            do {
                result = .success(try await fetch(connection, period, now))
            } catch {
                result = .failure(error)
            }
            // The user may have connected elsewhere in the meantime.
            guard source == connection, settings.connection == connection else { return }
            loading.remove(period)
            switch result {
            case .success(let stats):
                loaded[period] = stats
                loadedAt[period] = now
                errors[period] = nil
            case .failure(let error):
                errors[period] = error.localizedDescription
            }
        }.value
    }

    private func fetch(_ connection: AIUsageConnection, _ period: AIUsagePeriod, _ now: Date) async throws -> AIUsageStats {
        let client = self.client
        let interval = period.interval(now: now, calendar: calendar)
        let before = period.previousInterval(now: now, calendar: calendar)
        async let summary = client.summary(connection, in: interval)
        async let previous = client.summary(connection, in: before)
        async let hours = client.hours(connection, in: interval)
        async let sessions = client.costliestSessions(connection, in: interval, limit: 10)
        async let machines = client.machines(connection)
        return try await AIUsageStats(
            period: period,
            interval: interval,
            slots: period.slots(now: now, calendar: calendar),
            summary: summary,
            previous: previous.totals,
            hours: hours,
            sessions: sessions,
            machines: machines
        )
    }
}
