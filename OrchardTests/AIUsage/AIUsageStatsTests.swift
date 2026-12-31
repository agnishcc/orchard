import Foundation
import XCTest
@testable import Orchard

@MainActor
final class AIUsageStatsTests: XCTestCase {
    private let server = EmilyFakeServer.shared

    /// 1:40 in the afternoon of Thursday 10 January, at UTC+5:30.
    private let now = AIUsageTime.date("2030-01-10T08:10:00Z")!

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 19_800)!
        calendar.firstWeekday = 2
        return calendar
    }()

    private let connection = AIUsageConnection(
        baseURL: URL(string: "https://ai-usage.example.com")!, apiToken: "test-token"
    )

    private func makeStore() -> (store: AIUsageStatsStore, settings: AIUsageSettings) {
        server.reset()
        let suiteName = "com.orchard.tests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let settings = AIUsageSettings(
            defaults: UserDefaults(suiteName: suiteName)!, tokenStore: AIUsageInMemoryTokenStore()
        )
        XCTAssertTrue(settings.setConnection(connection))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [EmilyMockURLProtocol.self]
        let client = AIUsageClient(session: URLSession(configuration: config))
        return (AIUsageStatsStore(settings: settings, client: client, calendar: calendar), settings)
    }

    // MARK: - Fixtures

    private static func totals(_ tokens: Int, cost: Double, turns: Int = 1) -> String {
        """
        {"input_tokens":\(tokens),"output_tokens":0,"cache_read_tokens":0,"cache_write_tokens":0,
         "reasoning_tokens":0,"total_tokens":\(tokens),"turns":\(turns),"sessions":1,
         "estimated_cost_usd":\(cost),"cache_hit_rate":0.95}
        """
    }

    private static func hour(_ bucket: String, _ provider: String, cost: Double, turns: Int = 1) -> String {
        #"{"bucket":"\#(bucket)","group":"\#(provider)","totals":\#(totals(1_000, cost: cost, turns: turns))}"#
    }

    private static func summary(cost: Double) -> String {
        """
        {"since":"x","until":"y","totals":\(totals(3_000, cost: cost)),
         "by_provider":[{"provider":"claude","is_subscription":true,"models":[],"harnesses":[],"share_percent":100,
                         "totals":\(totals(3_000, cost: cost))}],
         "by_model":[{"provider":"claude","model":"model-a","providers":[],"harnesses":[],"variants":[],
                      "share_percent":90,"totals":\(totals(2_000, cost: cost))},
                     {"provider":"claude","model":"model-b","providers":[],"harnesses":[],"variants":[],
                      "share_percent":10,"totals":\(totals(1_000, cost: 0))}],
         "by_harness":[{"harness":"bot","profiles":["one","two"],"providers":[],"machines":[],"share_percent":100,
                        "totals":\(totals(3_000, cost: cost))}],
         "by_machine":[{"machine_id":"desk","share_percent":100,"totals":\(totals(3_000, cost: cost))}],
         "by_agent":[{"agent":"bot:one","totals":\(totals(1_000, cost: 1))},{"agent":"bot","totals":\(totals(1_000, cost: 1))},
                     {"agent":"botany","totals":\(totals(1_000, cost: 1))}]}
        """
    }

    private func answerEverything(cost: Double = 30) {
        server.on("GET token-usage/summary", .json(Self.summary(cost: cost)))
        server.on("GET token-usage/timeseries", .json("""
        {"since":"x","until":"y","bucket":"hour","group_by":"provider","points":[
          \(Self.hour("2030-01-09T17:00:00Z", "claude", cost: 1)),
          \(Self.hour("2030-01-09T20:00:00Z", "codex", cost: 2)),
          \(Self.hour("2030-01-10T07:00:00Z", "claude", cost: 4, turns: 9)),
          \(Self.hour("2030-01-10T08:00:00Z", "claude", cost: 8)),
          \(Self.hour("2030-01-10T08:00:00Z", "someone-new", cost: 16))]}
        """))
        server.on("GET token-usage/sessions", .json("""
        {"since":"x","until":"y","sessions":[
          {"machine_id":"desk","agent":"bot:one","session_id":"s1","title":"Tidy up","project":"secret",
           "started_at":"2030-01-09T08:00:00Z","last_active_at":"2030-01-10T08:00:00.5Z","models":["model-a"],
           "totals":\(Self.totals(1_000, cost: 5))},
          {"machine_id":"desk","agent":"claude","session_id":"s2","started_at":"2030-01-09T08:00:00Z",
           "last_active_at":"2030-01-10T08:00:00Z","models":[],"totals":\(Self.totals(1_000, cost: 4))}]}
        """))
        server.on("GET token-usage/hosts", .json("""
        {"hosts":[{"machine_id":"desk","os":"linux","last_sync_at":"2030-01-10T08:00:00.123456789Z","agents":["bot"],"sessions_synced":2},
                  {"machine_id":"shelf","last_sync_at":"2030-01-08T08:00:00Z","agents":[],"sessions_synced":0,"last_error":"disk full"}]}
        """))
    }

    // MARK: - Periods

    func testPeriodsAreWholeLocalDays() {
        let week = AIUsagePeriod.week.interval(now: now, calendar: calendar)
        XCTAssertEqual(week.start, AIUsageTime.date("2030-01-03T18:30:00Z"))
        XCTAssertEqual(week.end, now)

        let before = AIUsagePeriod.week.previousInterval(now: now, calendar: calendar)
        XCTAssertEqual(before.start, AIUsageTime.date("2029-12-27T18:30:00Z"))
        XCTAssertEqual(before.end, AIUsageTime.date("2030-01-03T08:09:59Z"), "today isn't over, so neither is its match")

        let day = AIUsagePeriod.day.interval(now: now, calendar: calendar)
        XCTAssertEqual(day.duration, 86_400)
        let dayBefore = AIUsagePeriod.day.previousInterval(now: now, calendar: calendar)
        XCTAssertLessThan(dayBefore.end, day.start)
        XCTAssertEqual(dayBefore.duration, 86_399)
    }

    func testSlotsCoverThePeriodWithoutGaps() {
        XCTAssertEqual(
            AIUsagePeriod.allCases.map { $0.slots(now: now, calendar: calendar).count }, [24, 7, 30, 13]
        )
        for period in AIUsagePeriod.allCases {
            let slots = period.slots(now: now, calendar: calendar)
            for (slot, next) in zip(slots, slots.dropFirst()) {
                XCTAssertEqual(slot.end, next.start)
            }
            XCTAssertTrue(slots.last!.contains(now))
        }
        let hours = AIUsagePeriod.day.slots(now: now, calendar: calendar)
        XCTAssertEqual(hours.first?.start, AIUsageTime.date("2030-01-09T09:00:00Z"))
        XCTAssertEqual(hours.last?.start, AIUsageTime.date("2030-01-10T08:00:00Z"))
    }

    // MARK: - Loading

    func testLoadsEverythingForThePeriod() async throws {
        let (store, _) = makeStore()
        answerEverything()
        await store.load(now: now)
        XCTAssertNil(store.errorMessage)
        let stats = try XCTUnwrap(store.stats)

        XCTAssertEqual(stats.summary.totals.estimatedCostUsd, 30)
        XCTAssertEqual(stats.summary.providers.map(\.name), ["Claude"])
        XCTAssertEqual(stats.sessions.map(\.displayTitle), ["Tidy up", "Claude Code"])
        XCTAssertEqual(stats.sessions[0].toolName, "Bot · One")
        XCTAssertNotNil(stats.sessions[0].lastActiveDate)
        XCTAssertEqual(stats.machines.map(\.problem), [nil, "disk full"])
        XCTAssertNotNil(stats.machines[0].lastSyncDate)

        let summaries = server.requests("GET token-usage/summary").map(\.query)
        XCTAssertEqual(
            Set(summaries.compactMap { $0["since"] }), ["2030-01-03T18:30:00Z", "2029-12-27T18:30:00Z"]
        )
        let hours = try XCTUnwrap(server.requests("GET token-usage/timeseries").first?.query)
        XCTAssertEqual(hours["bucket"], "hour")
        XCTAssertEqual(hours["group_by"], "provider")
        XCTAssertEqual(server.requests("GET token-usage/sessions").first?.query["sort"], "cost")
        XCTAssertEqual(server.requests.first?.headers["Authorization"], "Bearer test-token")
    }

    func testEachPeriodIsLoadedOnceAndKept() async {
        let (store, _) = makeStore()
        answerEverything()
        await store.loadIfStale(now: now)
        await store.loadIfStale(now: now.addingTimeInterval(30))
        XCTAssertEqual(server.requests("GET token-usage/hosts").count, 1)

        store.period = .month
        XCTAssertNil(store.stats, "a week's numbers must not show as a month's")
        await store.loadIfStale(now: now)
        XCTAssertEqual(store.stats?.period, .month)
        store.period = .week
        XCTAssertEqual(store.stats?.period, .week)

        await store.loadIfStale(now: now.addingTimeInterval(90))
        XCTAssertEqual(server.requests("GET token-usage/hosts").count, 3)
    }

    func testAFailedLoadKeepsTheLastStatsAndDisconnectingClearsThem() async {
        let (store, settings) = makeStore()
        answerEverything()
        await store.load(now: now)
        server.on("GET token-usage/hosts", .networkError(.cannotConnectToHost))
        await store.load(now: now)
        XCTAssertNotNil(store.stats)
        XCTAssertNotNil(store.errorMessage)

        XCTAssertTrue(settings.setConnection(nil))
        XCTAssertNil(store.stats)
        XCTAssertNil(store.errorMessage)
    }

    // MARK: - Charts

    func testBarsUseLocalDaysAndGroupUnknownProviders() async throws {
        let (store, _) = makeStore()
        answerEverything()
        await store.load(now: now)
        let stats = try XCTUnwrap(store.stats)
        let bars = stats.bars(.cost, order: ["codex", "claude"])

        // 20:00 UTC on the 9th is already the 10th here.
        let ninth = AIUsageTime.date("2030-01-08T18:30:00Z")!
        let tenth = AIUsageTime.date("2030-01-09T18:30:00Z")!
        XCTAssertEqual(bars, [
            AIUsageBar(slot: ninth, series: "claude", value: 1),
            AIUsageBar(slot: tenth, series: "codex", value: 2),
            AIUsageBar(slot: tenth, series: "claude", value: 12),
            AIUsageBar(slot: tenth, series: AIUsageBar.other, value: 16),
        ])
        XCTAssertEqual(stats.bars(.tokens, order: []).map(\.value), [1_000, 4_000])
    }

    func testBusyHoursCoverTheWeek() async throws {
        let (store, _) = makeStore()
        answerEverything()
        await store.load(now: now)
        let hours = try XCTUnwrap(store.stats).busyHours(calendar: calendar)
        XCTAssertEqual(hours.count, 168)
        XCTAssertEqual(Set(hours.map(\.id)).count, 168)
        XCTAssertEqual(hours.first?.weekday, 2, "the week starts on this calendar's first day")
        XCTAssertEqual(hours.last?.weekday, 1)
        // 07:00 UTC is 12:30 here, on a Thursday.
        XCTAssertEqual(hours.max { $0.turns < $1.turns }, AIUsageBusyHour(weekday: 5, hour: 12, turns: 9))
    }

    func testProvidersInTheChartHaveTheirOwnColours() {
        XCTAssertEqual(Set(AIUsagePalette.order).count, AIUsagePalette.order.count)
        XCTAssertFalse(AIUsagePalette.order.contains(AIUsageBar.other))
        XCTAssertEqual(AIUsagePalette.color("someone-new"), .gray)
    }

    // MARK: - Breakdowns

    func testSharesSortByWhatIsShown() async throws {
        let (store, _) = makeStore()
        answerEverything()
        await store.load(now: now)
        let summary = try XCTUnwrap(store.stats).summary

        XCTAssertEqual(AIUsageShare.sorted(summary.models, by: .cost).map(\.name), ["model-a", "model-b"])
        XCTAssertEqual(AIUsageMeasure.cost.text(summary.models[1].totals), "No price")
        XCTAssertEqual(AIUsageMeasure.tokens.text(summary.models[1].totals), 1_000.formatted())
        XCTAssertNil(summary.models[1].totals.costPerMillionTokens)
        XCTAssertEqual(try XCTUnwrap(summary.models[0].totals.costPerMillionTokens), 15_000, accuracy: 0.001)

        XCTAssertEqual(summary.profiles(of: "bot").map(\.name), ["One", "Default"], "botany is another tool")
        XCTAssertTrue(summary.profiles(of: "botany").isEmpty)
    }

    // MARK: - Amounts

    func testAmounts() {
        XCTAssertEqual(
            [0, 0.004, 0.06, 4.2, 99.994, 484.33].map(AIUsageAmount.dollars),
            ["$0", "<$0.01", "$0.06", "$4.20", "$99.99", "$484"]
        )
        XCTAssertEqual(
            [0, 950, 12_340, 999_960, 1_000_000, 8_405_899, 468_479_670, 1_113_484_873].map(AIUsageAmount.count),
            ["0", "950", "12.3K", "1M", "1M", "8.41M", "468M", "1.11B"]
        )
        XCTAssertEqual(AIUsageAmount.count(8_231), 8_231.formatted())
        XCTAssertEqual(AIUsageAmount.change(from: 200, to: 450), "+125%")
        XCTAssertEqual(AIUsageAmount.change(from: 200, to: 150), "−25%")
        XCTAssertEqual(AIUsageAmount.change(from: 200, to: 200), "0%")
        XCTAssertNil(AIUsageAmount.change(from: 0, to: 5))
    }

    func testNames() {
        XCTAssertEqual(["claude", "opencode-go", "someone-new"].map(AIUsageName.provider), ["Claude", "OpenCode Go", "Someone New"])
        XCTAssertEqual(AIUsageName.tool("claude"), "Claude Code")
    }
}
