import XCTest
@testable import Orchard

@MainActor
final class EmilyStoreTests: XCTestCase {
    private let server = EmilyFakeServer.shared
    private let january = EmilyMonth(year: 2030, month: 1)!

    /// Runs `test` with its own defaults, connected unless `connected` is false.
    private func withStore(
        connected: Bool = true,
        _ test: (EmilyStore, EmilySettings, EmilyInMemoryTokenStore) async throws -> Void
    ) async throws {
        server.reset()
        let suite = "com.orchard.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let tokens = EmilyInMemoryTokenStore()
        let settings = EmilySettings(defaults: defaults, tokenStore: tokens)
        if connected { XCTAssertTrue(settings.saveConnection(EmilyFixtures.connection)) }
        let store = EmilyStore(settings: settings, client: EmilyMockURLProtocol.makeClient())
        try await test(store, settings, tokens)

        // A failed change reloads in the background. Let that end before the next test.
        await Task.yield()
        await store.refresh()
        while store.isRefreshing {
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func assertFails(_ action: () async throws -> Void, line: UInt = #line) async {
        do {
            try await action()
            XCTFail("Expected an error", line: line)
        } catch {}
    }

    // MARK: - Settings

    func testSettingsPersistAndDisconnect() async throws {
        let suite = "com.orchard.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let tokens = EmilyInMemoryTokenStore()
        let settings = EmilySettings(defaults: defaults, tokenStore: tokens)
        XCTAssertNil(settings.connection)
        XCTAssertEqual(settings.theme, .mint)

        XCTAssertTrue(settings.saveConnection(EmilyFixtures.connection))
        settings.theme = .coral
        let relaunched = EmilySettings(defaults: defaults, tokenStore: tokens)
        XCTAssertEqual(relaunched.connection, EmilyFixtures.connection)
        XCTAssertEqual(relaunched.theme, .coral)
        XCTAssertFalse(defaults.dictionaryRepresentation().values.contains { $0 as? String == "test-token" })

        tokens.shouldFailWrite = true
        XCTAssertFalse(relaunched.disconnect())
        XCTAssertNotNil(relaunched.connection)
        tokens.shouldFailWrite = false
        XCTAssertTrue(relaunched.disconnect())
        XCTAssertNil(relaunched.connection)
    }

    func testRereadsATokenThatWasLockedAtLaunch() async throws {
        try await withStore { _, settings, tokens in
            let saved = tokens.value
            XCTAssertTrue(settings.disconnect())
            XCTAssertTrue(settings.saveConnection(EmilyConnection(baseURL: EmilyFixtures.connection.baseURL, apiToken: "")))
            XCTAssertNil(settings.connection)
            tokens.value = saved
            XCTAssertEqual(settings.resolveConnection(), EmilyFixtures.connection)
        }
    }

    // MARK: - Connecting and loading

    func testConnectReportsMissingScopes() async throws {
        try await withStore(connected: false) { store, settings, _ in
            XCTAssertEqual(store.health, .notConfigured)
            server.onRefresh(emis: [EmilyFixtures.emi()], scopes: [.emisRead, .statsRead])
            let missing = try await store.connect(address: "emily.example.com", token: " test-token ")
            XCTAssertTrue(missing.contains(.paymentsWrite))
            XCTAssertEqual(settings.connection, EmilyFixtures.connection)
            XCTAssertEqual(store.emis.count, 1)
            XCTAssertFalse(store.allows(.auditRead))
            XCTAssertTrue(store.allows(.statsRead))
            XCTAssertTrue(server.requests("GET accounts").isEmpty, "not asked for what the token can't read")
            XCTAssertNil(store.errorMessage)
        }
    }

    func testConnectSavesNothingWithoutTheReadScope() async throws {
        try await withStore(connected: false) { store, settings, _ in
            server.onRefresh(scopes: [.statsRead])
            await assertFails { _ = try await store.connect(address: "emily.example.com", token: "test-token") }
            XCTAssertNil(settings.connection)
        }
    }

    func testFailedRefreshKeepsWhatWasLoaded() async throws {
        try await withStore { store, _, _ in
            server.onRefresh(emis: [EmilyFixtures.emi()])
            await store.refresh()
            server.on("GET stats", .networkError(.timedOut))
            await store.refresh()
            XCTAssertEqual(store.emis.count, 1)
            XCTAssertNotNil(store.errorMessage)
            XCTAssertFalse(store.health.isConnected)
        }
    }

    func testDisconnectClearsData() async throws {
        try await withStore { store, _, _ in
            server.onRefresh(emis: [EmilyFixtures.emi()])
            await store.refresh()
            store.filter.query = "desk"
            try store.disconnect()
            XCTAssertTrue(store.emis.isEmpty)
            XCTAssertNil(store.stats)
            XCTAssertEqual(store.filter, EmilyFilter())
            XCTAssertEqual(store.health, .notConfigured)
        }
    }

    // MARK: - Payments

    func testRetryingMarkPaidReusesTheKeyUntilItIsSettled() async throws {
        try await withStore { store, _, _ in
            server.onRefresh(emis: [EmilyFixtures.emi(prepaidPaise: 40_000)])
            await store.refresh()
            let route = "POST emis/emi-1/payments"
            server.on(
                route,
                .networkError(.timedOut),
                .json(#"{"code":"bad_request","message":"no"}"#, status: 400),
                .json(EmilyFixtures.payment(), status: 201)
            )
            await assertFails { try await store.markPaid(emiID: "emi-1", period: january) }
            await assertFails { try await store.markPaid(emiID: "emi-1", period: january) }
            try await store.markPaid(emiID: "emi-1", period: january)

            let sent = server.requests(route)
            XCTAssertEqual(sent.count, 3)
            XCTAssertNotNil(sent[0].idempotencyKey)
            XCTAssertEqual(sent[0].idempotencyKey, sent[1].idempotencyKey, "a timeout may have gone through")
            XCTAssertNotEqual(sent[1].idempotencyKey, sent[2].idempotencyKey, "a refusal is final")
            XCTAssertEqual(try sent[0].json()["amount_paise"] as? Int, 60_050, "only what is still due")
            XCTAssertNil(try sent[0].json()["paid_on"], "the server picks its own today")
        }
    }

    func testUndoDeletesTheInstalmentPayment() async throws {
        try await withStore { store, _, _ in
            server.onRefresh(emis: [EmilyFixtures.emi(firstMonthPayment: EmilyFixtures.payment())])
            await store.refresh()
            server.on("DELETE payments/pay-1", .json("", status: 204))
            try await store.undoPaid(emiID: "emi-1", period: january)
            XCTAssertEqual(server.requests("DELETE payments/pay-1").count, 1)
        }
    }

    func testUndoExplainsAMonthPaidByAPrepayment() async throws {
        try await withStore { store, _, _ in
            server.onRefresh(emis: [EmilyFixtures.emi(firstMonthPayment: EmilyFixtures.payment(kind: "prepay"))])
            await store.refresh()
            do {
                try await store.undoPaid(emiID: "emi-1", period: january)
                XCTFail("Expected an error")
            } catch {
                XCTAssertEqual(error as? EmilyError, .monthPaidOtherwise)
            }
        }
    }

    func testBulkListsOnlyWhatIsDueInTheServersMonth() async throws {
        try await withStore { store, _, _ in
            server.onRefresh(emis: [
                EmilyFixtures.emi(id: "1", name: "Desk"),
                EmilyFixtures.emi(id: "2", name: "Chair", prepaidPaise: 40_000),
                EmilyFixtures.emi(id: "3", archived: true),
                EmilyFixtures.emi(id: "4", firstMonthPayment: EmilyFixtures.payment(emi: "4")),
            ])
            await store.refresh()
            XCTAssertEqual(store.today, "2030-01-01")
            XCTAssertEqual(store.dueThisMonth.map(\.id), ["2", "1"])
            XCTAssertEqual(store.dueThisMonth.map(\.amountPaise), [60_050, 100_050])
        }
    }

    func testBulkKeyFollowsTheSelection() async throws {
        try await withStore { store, _, _ in
            server.onRefresh(emis: [EmilyFixtures.emi(id: "1"), EmilyFixtures.emi(id: "2")])
            await store.refresh()
            let items = store.dueThisMonth.map(\.request)
            let route = "POST payments/bulk"
            server.on(route, .networkError(.timedOut))
            await assertFails { try await store.markPaid(items) }
            await assertFails { try await store.markPaid(items) }
            await assertFails { try await store.markPaid([items[0]]) }

            let keys = server.requests(route).map(\.idempotencyKey)
            XCTAssertEqual(keys.count, 3)
            XCTAssertEqual(keys[0], keys[1])
            XCTAssertNotEqual(keys[1], keys[2], "the same key with other payments would be refused")
        }
    }

    func testDeletingAPaymentForgetsUnsettledKeys() async throws {
        try await withStore { store, _, _ in
            server.onRefresh(emis: [EmilyFixtures.emi()])
            await store.refresh()
            let items = store.dueThisMonth.map(\.request)
            let route = "POST payments/bulk"
            server.on(route, .networkError(.timedOut))
            await assertFails { try await store.markPaid(items) }

            server.on("DELETE payments/pay-1", .json("", status: 204))
            try await store.deletePayment(try EmilyFixtures.decode(EmilyFixtures.payment()))
            await assertFails { try await store.markPaid(items) }

            let keys = server.requests(route).map(\.idempotencyKey)
            XCTAssertNotEqual(keys[0], keys[1], "the old key would replay the deleted payment")
        }
    }

    // MARK: - Activity

    private final class Offsets {
        var values: [Int] = []
    }

    private func entry(_ id: Int) throws -> EmilyActivity {
        let page: EmilyActivityPage = try EmilyFixtures.decode(EmilyFixtures.activity(["\(id)"], limit: 1))
        return page.items[0]
    }

    func testActivityLoadsPagesAndSkipsRepeats() async throws {
        let feed = EmilyActivityFeed()
        // Entry 9 arrived after the first page, pushing 2 onto the second.
        let pages = try [
            0: EmilyActivityPage(items: [entry(1), entry(2)], limit: 2),
            2: EmilyActivityPage(items: [entry(2), entry(3)], limit: 2),
            4: EmilyActivityPage(items: [entry(4)], limit: 2),
        ]
        let asked = Offsets()
        let loader: EmilyActivityFeed.Loader = { _, offset in
            asked.values.append(offset)
            return try XCTUnwrap(pages[offset])
        }
        await feed.reload(type: nil, using: loader)
        XCTAssertTrue(feed.hasMore)
        await feed.loadMore(using: loader)
        await feed.loadMore(using: loader)
        await feed.loadMore(using: loader)
        XCTAssertEqual(feed.entries.map(\.id), ["1", "2", "3", "4"])
        XCTAssertFalse(feed.hasMore)
        XCTAssertEqual(asked.values, [0, 2, 4])
    }

    func testActivityKeepsEntriesWhenAPageFails() async throws {
        let feed = EmilyActivityFeed()
        let first = EmilyActivityPage(items: [try entry(1)], limit: 1)
        await feed.reload(type: .emi) { type, _ in
            XCTAssertEqual(type, .emi)
            return first
        }
        await feed.loadMore { _, _ in throw EmilyError.forbidden("audit:read") }
        XCTAssertEqual(feed.entries.count, 1)
        XCTAssertNotNil(feed.errorMessage)
        XCTAssertTrue(feed.hasMore)
        XCTAssertFalse(feed.isLoading)
    }
}
