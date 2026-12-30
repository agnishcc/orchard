import Foundation
import XCTest
@testable import Orchard

private final class BotQStoreMockBox: @unchecked Sendable {
    static let shared = BotQStoreMockBox()
    private let lock = NSLock()
    private var _handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _handler
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _handler = newValue
        }
    }
}

private final class BotQStoreMockURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = BotQStoreMockBox.shared.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@MainActor
final class BotQStoreTests: XCTestCase {
    private func makeFixture() -> (
        defaults: UserDefaults,
        suiteName: String,
        settings: BotQSettings,
        client: BotQClient
    ) {
        let suiteName = "com.orchard.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let tokenStore = BotQInMemoryTokenStore()
        let settings = BotQSettings(defaults: defaults, tokenStore: tokenStore)
        _ = settings.saveConnection(
            address: "https://botq.example.com",
            token: "token-12345678901234567890123456789012"
        )
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BotQStoreMockURLProtocol.self]
        let client = BotQClient(session: URLSession(configuration: config))
        return (defaults, suiteName, settings, client)
    }

    func testInitialRefreshAndCRUDUpdatesCounts() async throws {
        let (defaults, suiteName, settings, client) = makeFixture()
        defer {
            BotQStoreMockBox.shared.handler = nil
            defaults.removePersistentDomain(forName: suiteName)
        }

        BotQStoreMockBox.shared.handler = { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            let json: String
            var statusCode = 200

            switch (method, path) {
            case ("GET", "/v1/status"):
                json = """
                {"ok":true,"service":"hermes-botq","version":"0.1.0","db_ok":true,"profile_count":1,
                 "totals":{"total":1,"pending":1,"delayed":0,"leased":0,"done":0,"dead":0,"expired":0}}
                """
            case ("GET", "/v1/profiles"):
                json = """
                {"ok":true,"profiles":[
                  {"id":"helper","display_name":"Helper","is_default":false,"has_avatar":false,"has_bot_inbox":true,
                   "counts":{"total":1,"pending":1,"delayed":0,"leased":0,"done":0,"dead":0,"expired":0}}
                ]}
                """
            case ("POST", "/v1/profiles/helper/messages"):
                statusCode = 201
                json = """
                {"ok":true,"deduplicated":false,"message":{
                  "id":2,"inbox":"helper","sender":"orchard","kind":"note","body":"hello","status":"pending",
                  "priority":0,"attempts":0,"max_attempts":3,"created_at":1800000000,"deliver_at":1800000000
                }}
                """
            case ("POST", "/v1/profiles/helper/messages/2/mark-done"):
                json = """
                {"ok":true,"marked":true,"message":{
                  "id":2,"inbox":"helper","sender":"orchard","kind":"note","body":"hello","status":"done",
                  "priority":0,"attempts":0,"max_attempts":3,"created_at":1800000000,"deliver_at":1800000000,"taken_at":1800000010
                }}
                """
            case ("DELETE", "/v1/profiles/helper/messages/2"):
                json = """
                {"ok":true,"deleted":true,"id":2,"inbox":"helper"}
                """
            default:
                statusCode = 404
                json = "{\"ok\":false,\"error\":\"not_found\",\"message\":\"not found\"}"
            }

            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(json.utf8))
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("botq-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bots = BotQBotStore(directory: directory)
        let store = BotQStore(
            settings: settings,
            client: client,
            bots: bots,
            channels: BotQChannelStore(directory: directory, settings: settings, client: client)
        )
        await store.refreshOnFirstOpenIfNeeded()

        XCTAssertTrue(store.connectionHealth.isConnected)
        XCTAssertEqual(store.profiles.count, 1)
        XCTAssertEqual(store.profile(for: "helper")?.counts.pending, 1)
        XCTAssertEqual(bots.bots.map(\.id), ["helper"])
        XCTAssertTrue(store.botsNotAdded.isEmpty)

        let created = try await store.sendMessage(
            to: "helper",
            from: "orchard",
            body: "hello",
            kind: "note",
            priority: 0,
            thread: nil,
            idempotencyKey: "k-1"
        )
        XCTAssertEqual(created.id, 2)
        XCTAssertEqual(store.profile(for: "helper")?.counts.pending, 2)
        XCTAssertEqual(store.messages(for: "helper").count, 1)

        let updated = try await store.markDone(profileID: "helper", message: created)
        XCTAssertEqual(updated.parsedStatus, .done)
        XCTAssertEqual(store.profile(for: "helper")?.counts.pending, 1)
        XCTAssertEqual(store.profile(for: "helper")?.counts.done, 1)

        try await store.deleteMessage(profileID: "helper", message: updated)
        XCTAssertTrue(store.messages(for: "helper").isEmpty)
        XCTAssertEqual(store.profile(for: "helper")?.counts.total, 1)
        XCTAssertEqual(store.profile(for: "helper")?.counts.done, 0)
    }
}
