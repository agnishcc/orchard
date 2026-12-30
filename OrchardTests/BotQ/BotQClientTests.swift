import Foundation
import XCTest
@testable import Orchard

final class BotQMockURLProtocolBox: @unchecked Sendable {
    static let shared = BotQMockURLProtocolBox()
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

final class BotQMockURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = BotQMockURLProtocolBox.shared.handler else {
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

final class BotQClientTests: XCTestCase {
    private func makeFixture() -> (client: BotQClient, connection: BotQConnection) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BotQMockURLProtocol.self]
        let client = BotQClient(session: URLSession(configuration: config))
        let connection = BotQConnection(
            baseURL: URL(string: "https://botq.example.com")!,
            apiToken: "test-token-123456789012345678901234567890"
        )
        return (client, connection)
    }

    func testFetchStatusSendsBearerTokenAndDecodesResponse() async throws {
        let (client, connection) = makeFixture()
        defer { BotQMockURLProtocolBox.shared.handler = nil }

        BotQMockURLProtocolBox.shared.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/status")
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer test-token-123456789012345678901234567890"
            )
            let data = """
            {
              "ok": true,
              "service": "hermes-botq",
              "version": "0.1.0",
              "db_ok": true,
              "profile_count": 4,
              "totals": {
                "total": 10, "pending": 5, "delayed": 0, "leased": 0, "done": 5, "dead": 0, "expired": 0
              }
            }
            """.data(using: .utf8)!
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, data)
        }

        let status = try await client.fetchStatus(connection: connection)
        XCTAssertTrue(status.dbOK)
        XCTAssertEqual(status.profileCount, 4)
        XCTAssertEqual(status.totals.pending, 5)
    }

    func testUnauthorizedMapsToBotQErrorUnauthorized() async {
        let (client, connection) = makeFixture()
        defer { BotQMockURLProtocolBox.shared.handler = nil }

        BotQMockURLProtocolBox.shared.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data())
        }

        do {
            _ = try await client.fetchProfiles(connection: connection)
            XCTFail("Expected unauthorized error")
        } catch let error as BotQError {
            XCTAssertEqual(error, .unauthorized)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testAvatarReturns304NotModifiedWhenETagMatches() async throws {
        let (client, connection) = makeFixture()
        defer { BotQMockURLProtocolBox.shared.handler = nil }

        BotQMockURLProtocolBox.shared.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/profiles/helper/avatar")
            XCTAssertEqual(request.value(forHTTPHeaderField: "If-None-Match"), "\"etag-1\"")
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 304,
                httpVersion: nil,
                headerFields: ["ETag": "\"etag-1\""]
            )!
            return (response, Data())
        }

        let result = try await client.fetchAvatar(
            connection: connection,
            profileID: "helper",
            etag: "\"etag-1\""
        )
        if case .notModified = result {
            // Expected
        } else {
            XCTFail("Expected .notModified")
        }
    }

    func testTLSUntrustedErrorMapsWithGuidance() async {
        let (client, connection) = makeFixture()
        defer { BotQMockURLProtocolBox.shared.handler = nil }

        BotQMockURLProtocolBox.shared.handler = { _ in
            throw URLError(.serverCertificateUntrusted)
        }

        do {
            _ = try await client.fetchStatus(connection: connection)
            XCTFail("Expected tlsUntrusted error")
        } catch let error as BotQError {
            XCTAssertEqual(error, .tlsUntrusted)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
