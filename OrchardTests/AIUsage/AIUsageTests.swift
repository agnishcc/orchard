import Foundation
import UIKit
import XCTest
@testable import Orchard

@MainActor
private final class AIUsageInMemoryTokenStore: AIUsageTokenStoring {
    var value = ""
    var shouldFailWrite = false

    func readToken() -> String { value }

    func writeToken(_ token: String) -> Bool {
        guard !shouldFailWrite else { return false }
        value = token
        return true
    }
}

@MainActor
final class AIUsageTests: XCTestCase {
    private let server = EmilyFakeServer.shared

    private struct Fixture {
        let store: AIUsageStore
        let settings: AIUsageSettings
        let tokens: AIUsageInMemoryTokenStore
        let defaults: UserDefaults
    }

    private func makeFixture(connected: Bool = true, pollLimit: Int = 5) -> Fixture {
        server.reset()
        let suiteName = "com.orchard.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let tokens = AIUsageInMemoryTokenStore()
        let settings = AIUsageSettings(defaults: defaults, tokenStore: tokens)
        if connected {
            XCTAssertTrue(settings.setConnection(connection))
        }
        let store = AIUsageStore(
            settings: settings, client: makeClient(), pollInterval: .milliseconds(1), pollLimit: pollLimit
        )
        return Fixture(store: store, settings: settings, tokens: tokens, defaults: defaults)
    }

    private func makeClient() -> AIUsageClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [EmilyMockURLProtocol.self]
        return AIUsageClient(session: URLSession(configuration: config))
    }

    private let connection = AIUsageConnection(
        baseURL: URL(string: "https://ai-usage.example.com")!, apiToken: "test-token"
    )

    private static func auth(_ scopes: String...) -> String {
        let list = scopes.map { "\"\($0)\"" }.joined(separator: ",")
        return #"{"token_id":"t1","name":"phone","prefix":"aiu_v1_x","scopes":[\#(list)],"created_at":"2030-01-01T00:00:00Z"}"#
    }

    private static func usage(percent: Double = 42, inFlight: Bool = false) -> String {
        """
        {"updated_at":"2030-01-01T10:00:00.123456789Z","next_refresh_at":"2030-01-01T10:30:00Z",
         "refresh_in_flight":\(inFlight),"providers":[
          {"id":"alpha","name":"Alpha","account":"me@example.com","plan":"max",
           "windows":[{"label":"5h","used_percent":\(percent),"resets_at":"2030-01-01T12:00:00Z"},
                      {"label":"Spend · mo","used_percent":0.13}],
           "checked_at":"2030-01-01T10:00:00.5Z","stale":false},
          {"id":"beta","name":"Beta","windows":[],"checked_at":"","stale":false},
          {"id":"gamma","name":"Gamma","windows":[],"checked_at":"","error":"signed out","stale":true}]}
        """
    }

    private static func point(_ id: Int, _ label: String, _ percent: Double, at time: String) -> String {
        #"{"id":\#(id),"provider_id":"alpha","window_label":"\#(label)","used_percent":\#(percent),"recorded_at":"\#(time)"}"#
    }

    private static func history(_ points: [String]) -> String {
        #"{"provider":"alpha","since":"x","until":"y","points":[\#(points.joined(separator: ","))]}"#
    }

    // MARK: - Reading

    func testLoadReadsEveryProvider() async throws {
        let fixture = makeFixture()
        server.on("GET auth/me", .json(Self.auth("usage:read", "usage:refresh")))
        server.on("GET usage", .json(Self.usage()))
        await fixture.store.load()

        XCTAssertNil(fixture.store.errorMessage)
        XCTAssertEqual(fixture.store.providers.map(\.name), ["Alpha", "Beta", "Gamma"])
        let alpha = fixture.store.providers[0]
        XCTAssertEqual(alpha.subtitle, "Max · me@example.com")
        XCTAssertNil(alpha.problem)
        XCTAssertEqual(alpha.windows.map(\.usedPercent), [42, 0.13])
        XCTAssertEqual(alpha.windows[0].resetDate?.timeIntervalSince(alpha.checkedDate!), 7_200)
        XCTAssertNil(alpha.windows[1].resetDate)
        XCTAssertNil(fixture.store.providers[1].checkedDate)
        XCTAssertEqual(fixture.store.providers[2].problem, "signed out")
        XCTAssertEqual(server.requests("GET usage").first?.headers["Authorization"], "Bearer test-token")
        XCTAssertTrue(server.requests("POST refresh").isEmpty, "loading must not make the server check")
    }

    func testFailedLoadKeepsTheLastReadings() async {
        let fixture = makeFixture()
        server.on("GET auth/me", .json(Self.auth("usage:read")))
        server.on("GET usage", .json(Self.usage()), .networkError(.cannotConnectToHost), .json(Self.usage(percent: 50)))
        await fixture.store.load()
        await fixture.store.load()
        XCTAssertEqual(fixture.store.providers.count, 3)
        XCTAssertNotNil(fixture.store.errorMessage)
        await fixture.store.load()
        XCTAssertNil(fixture.store.errorMessage)
        XCTAssertEqual(server.requests("GET auth/me").count, 1)
    }

    // MARK: - Checking

    func testCheckWaitsForTheServerToFinish() async {
        let fixture = makeFixture()
        server.on("POST refresh", .json(#"{"refresh_id":"r","status":"accepted","providers":[],"coalesced":false}"#, status: 202))
        server.on(
            "GET usage",
            .json(Self.usage(percent: 1, inFlight: true)), .json(Self.usage(percent: 2, inFlight: true)),
            .json(Self.usage(percent: 3))
        )
        await fixture.store.check()
        XCTAssertEqual(server.requests("GET usage").count, 3)
        XCTAssertEqual(fixture.store.providers[0].windows[0].usedPercent, 3)
        XCTAssertNil(fixture.store.errorMessage)
        XCTAssertFalse(fixture.store.isChecking)
        XCTAssertEqual(server.requests("POST refresh").first?.query, [:])
    }

    func testCheckGivesUpEventually() async {
        let fixture = makeFixture(pollLimit: 3)
        server.on("POST refresh", .json("{}", status: 202))
        server.on("GET usage", .json(Self.usage(inFlight: true)))
        await fixture.store.check()
        XCTAssertEqual(server.requests("GET usage").count, 3)
        XCTAssertEqual(fixture.store.errorMessage, AIUsageError.checkTimedOut.localizedDescription)
    }

    func testCheckDuringTheCooldownJustLoads() async {
        let fixture = makeFixture()
        server.on("POST refresh", .json(#"{"code":"cooldown_active","message":"wait","request_id":"1"}"#, status: 429))
        server.on("GET usage", .json(Self.usage()))
        await fixture.store.check()
        XCTAssertNil(fixture.store.errorMessage)
        XCTAssertEqual(fixture.store.providers.count, 3)
    }

    func testCheckWithoutTheScopeJustLoads() async {
        let fixture = makeFixture()
        server.on("GET auth/me", .json(Self.auth("usage:read")))
        server.on("GET usage", .json(Self.usage()))
        await fixture.store.load()
        XCTAssertFalse(fixture.store.canCheck)
        await fixture.store.check()
        XCTAssertTrue(server.requests("POST refresh").isEmpty)
        XCTAssertEqual(server.requests("GET usage").count, 2)
    }

    // MARK: - History

    func testHistoryPagesUntilTheEnd() async throws {
        let client = makeFixture().store
        let time = "2030-01-01T10:00:00.000000001Z"
        let first = (1...1_000).map { Self.point($0, "5h", 1, at: time) }
        server.on(
            "GET history", .json(Self.history(first)),
            .json(Self.history([Self.point(1_000, "5h", 1, at: time), Self.point(1_001, "5h", 9, at: "2030-01-01T10:30:00Z")]))
        )
        let series = try await client.series(provider: "alpha", range: .month)
        XCTAssertEqual(series.map(\.samples.count), [1_001])
        XCTAssertEqual(series[0].peak, 9)
        let queries = server.requests("GET history").map(\.query)
        XCTAssertEqual(queries.count, 2)
        XCTAssertEqual(queries[0]["provider"], "alpha")
        XCTAssertEqual(queries[1]["since"], time)
    }

    func testHistoryGroupsByLimit() async throws {
        let store = makeFixture().store
        server.on("GET history", .json(Self.history([
            Self.point(1, "5h", 80, at: "2030-01-01T10:00:00Z"),
            Self.point(2, "Spend · mo", 4, at: "2030-01-01T10:00:00Z"),
            Self.point(3, "5h", 5, at: "2030-01-01T10:30:00.75Z"),
        ])))
        let series = try await store.series(provider: "alpha", range: .day, now: Date(timeIntervalSince1970: 1_893_542_400))
        XCTAssertEqual(series.map(\.label), ["5h", "Spend · mo"])
        XCTAssertEqual(series[0].latest, 5)
        XCTAssertEqual(series[0].peak, 80)
        XCTAssertEqual(server.requests("GET history").first?.query["since"], "2030-01-01T00:00:00Z")
    }

    // MARK: - Connection

    func testConnectSavesOnlyATokenThatCanRead() async throws {
        let fixture = makeFixture(connected: false)
        server.on("GET auth/me", .json(Self.auth("tokens:admin")), .json(Self.auth("usage:read")))
        server.on("GET usage", .json(Self.usage()))
        do {
            try await fixture.store.connect(address: "ai-usage.example.com", token: "a")
            XCTFail("Connected without usage:read")
        } catch {
            XCTAssertEqual(error as? AIUsageError, .missingReadScope)
        }
        XCTAssertNil(fixture.settings.connection)
        XCTAssertEqual(fixture.tokens.value, "")

        try await fixture.store.connect(address: "ai-usage.example.com/", token: " test-token\n")
        XCTAssertEqual(fixture.settings.connection, connection)
        XCTAssertEqual(fixture.store.providers.count, 3)

        let relaunched = AIUsageSettings(defaults: fixture.defaults, tokenStore: fixture.tokens)
        XCTAssertEqual(relaunched.connection, connection)

        fixture.tokens.shouldFailWrite = true
        XCTAssertThrowsError(try fixture.store.disconnect())
        XCTAssertNotNil(fixture.settings.connection)
        fixture.tokens.shouldFailWrite = false
        try fixture.store.disconnect()
        XCTAssertNil(fixture.settings.connection)
        XCTAssertTrue(fixture.store.providers.isEmpty)
        XCTAssertEqual(fixture.tokens.value, "")
    }

    func testServerErrorsAreExplained() async {
        let fixture = makeFixture()
        server.on("GET auth/me", .json(#"{"code":"token_expired","message":"bearer token has expired","request_id":"1"}"#, status: 401))
        await fixture.store.load()
        XCTAssertEqual(
            fixture.store.errorMessage,
            AIUsageError.unauthorized("bearer token has expired").localizedDescription
        )
    }

    // MARK: - Percentages

    func testPercentages() {
        XCTAssertEqual(AIUsagePercent.shown(used: 30, showsRemaining: false), 30)
        XCTAssertEqual(AIUsagePercent.shown(used: 30, showsRemaining: true), 70)
        XCTAssertEqual(AIUsagePercent.shown(used: 130, showsRemaining: true), 0)
        XCTAssertEqual([0, 0.13, 1, 42.4, 99.7, 100].map(AIUsagePercent.text), ["0%", "<1%", "1%", "42%", "99%", "100%"])
        XCTAssertEqual([69.9, 70, 90].map(AIUsagePercent.level(used:)), [.normal, .high, .critical])
    }

    // MARK: - Provider Icons

    func testBundledProviderIconsExistInAppBundle() {
        let expected = ["antigravity", "claude", "codex", "gemini", "minimax", "opencode-go"]
        XCTAssertEqual(AIUsageBundledIcon.knownProviderIDs, expected)
        for id in expected {
            for style in AIUsageIconStyle.allCases {
                let name = AIUsageBundledIcon.assetName(for: id, style: style)
                XCTAssertNotNil(name, "Missing asset name for \(id) (\(style))")
                if let name {
                    XCTAssertNotNil(
                        UIImage(named: name, in: .main, compatibleWith: nil),
                        "Missing bundled image asset \(name)"
                    )
                }
            }
        }
        XCTAssertEqual(
            AIUsageBundledIcon.assetName(for: " Claude ", style: .color),
            AIUsageBundledIcon.assetName(for: "claude", style: .color)
        )
        XCTAssertNil(AIUsageBundledIcon.assetName(for: "unknown-provider", style: .color))
        XCTAssertFalse(AIUsageBundledIcon.hasBundledIcon(for: "unknown-provider"))
    }

    func testIconStyleSettingPersists() {
        let fixture = makeFixture(connected: false)
        XCTAssertEqual(fixture.settings.iconStyle, .color)
        fixture.settings.iconStyle = .monochrome

        let relaunched = AIUsageSettings(defaults: fixture.defaults, tokenStore: fixture.tokens)
        XCTAssertEqual(relaunched.iconStyle, .monochrome)
    }

    func testCustomIconStoreSavesReloadsReplacesAndRemoves() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("aiusage-icons-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }

        let store = AIUsageIconStore(directory: directory)
        XCTAssertNil(store.storageError)
        XCTAssertFalse(store.hasCustomIcon(for: "claude"))

        let firstPNG = try XCTUnwrap(makeSamplePNG(color: .systemOrange))
        let secondPNG = try XCTUnwrap(makeSamplePNG(color: .systemBlue))

        try store.setCustomIcon(firstPNG, for: "Claude")
        XCTAssertTrue(store.hasCustomIcon(for: "claude"))
        XCTAssertNotNil(store.customImage(for: "claude"))
        XCTAssertEqual(store.customProviderIDs, ["claude"])

        let iconDir = directory.appendingPathComponent("Icons", isDirectory: true)
        let firstFiles = try FileManager.default.contentsOfDirectory(atPath: iconDir.path)
        XCTAssertEqual(firstFiles.count, 1)

        // Reload from disk.
        let reloaded = AIUsageIconStore(directory: directory)
        XCTAssertTrue(reloaded.hasCustomIcon(for: "claude"))
        XCTAssertNotNil(reloaded.customImage(for: "claude"))

        // Replace deletes previous file.
        try reloaded.setCustomIcon(secondPNG, for: "claude")
        let replacedFiles = try FileManager.default.contentsOfDirectory(atPath: iconDir.path)
        XCTAssertEqual(replacedFiles.count, 1)
        XCTAssertNotEqual(replacedFiles, firstFiles)

        // Remove cleans up.
        try reloaded.removeCustomIcon(for: "claude")
        XCTAssertFalse(reloaded.hasCustomIcon(for: "claude"))
        XCTAssertNil(reloaded.customImage(for: "claude"))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: iconDir.path).isEmpty)
    }

    func testCustomIconStoreDoesNotOverwriteCorruptFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("aiusage-corrupt-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not-json".utf8).write(to: directory.appendingPathComponent("icons.json"))

        let store = AIUsageIconStore(directory: directory)
        XCTAssertEqual(store.storageError, .corrupt)
        let png = try XCTUnwrap(makeSamplePNG(color: .systemRed))
        XCTAssertThrowsError(try store.setCustomIcon(png, for: "claude"))

        try store.setAsideDamagedFile()
        XCTAssertNil(store.storageError)
        try store.setCustomIcon(png, for: "claude")
        XCTAssertTrue(store.hasCustomIcon(for: "claude"))
    }

    private func makeSamplePNG(color: UIColor) -> Data? {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32))
        return renderer.image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }.pngData()
    }
}
