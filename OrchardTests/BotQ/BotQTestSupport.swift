import Foundation
import XCTest
@testable import Orchard

/// Answers each send with the next scripted outcome and records what was sent.
final class BotQSendRecorder: @unchecked Sendable {
    enum Outcome: Sendable {
        case accept
        case status(Int)
        case networkError(URLError.Code)
    }

    struct Sent: Equatable, Sendable {
        let path: String
        let body: String
        let kind: String
        let from: String
        let idempotencyKey: String?
    }

    private let lock = NSLock()
    private var outcomes: [Outcome] = []
    private var recorded: [Sent] = []

    var sent: [Sent] {
        lock.withLock { recorded }
    }

    /// Sends beyond the script are accepted.
    func script(_ next: Outcome...) {
        lock.withLock { outcomes = next }
    }

    func handle(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
        let payload = try JSONDecoder().decode(BotQSendMessageRequest.self, from: Self.body(of: request))
        let outcome = lock.withLock {
            recorded.append(
                Sent(
                    path: request.url?.path ?? "",
                    body: payload.body,
                    kind: payload.kind,
                    from: payload.from,
                    idempotencyKey: payload.idempotencyKey
                )
            )
            return outcomes.isEmpty ? Outcome.accept : outcomes.removeFirst()
        }
        let status: Int
        let json: String
        switch outcome {
        case .networkError(let code):
            throw URLError(code)
        case .status(let code):
            status = code
            json = "{\"ok\":false,\"error\":\"test\",\"message\":\"refused\"}"
        case .accept:
            status = 201
            json = """
            {"ok":true,"deduplicated":false,"message":{
              "id":1,"inbox":"helper","sender":"orchard","kind":"note","body":"x","status":"pending",
              "priority":0,"attempts":0,"max_attempts":3,"created_at":1800000000,"deliver_at":1800000000}}
            """
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (response, Data(json.utf8))
    }

    /// URLSession hands URLProtocol the body as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return data
    }
}

/// Stores in a temporary folder, talking to a scripted server.
@MainActor
final class BotQFixture {
    let directory: URL
    let settings: BotQSettings
    let recorder = BotQSendRecorder()

    private let suiteName: String
    private let defaults: UserDefaults
    private let client: BotQClient

    init(connected: Bool = true) {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("botq-tests-\(UUID().uuidString)", isDirectory: true)
        suiteName = "com.orchard.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        settings = BotQSettings(defaults: defaults, tokenStore: BotQInMemoryTokenStore())
        if connected {
            settings.saveConnection(address: "https://botq.example.com", token: "test-token")
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BotQMockURLProtocol.self]
        client = BotQClient(session: URLSession(configuration: config))
        let recorder = self.recorder
        BotQMockURLProtocolBox.shared.handler = { try recorder.handle($0) }
    }

    var channelsFile: URL {
        directory.appendingPathComponent("channels.json")
    }

    /// A new store reads the file again, like a relaunch.
    func makeChannelStore() -> BotQChannelStore {
        BotQChannelStore(directory: directory, settings: settings, client: client)
    }

    func makeBotStore() -> BotQBotStore {
        BotQBotStore(directory: directory)
    }

    func cleanUp() {
        BotQMockURLProtocolBox.shared.handler = nil
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }

    nonisolated static func profile(_ id: String, type: BotQBotType, name: String? = nil) -> BotQProfile {
        BotQProfile(
            id: id,
            botType: type,
            displayName: name ?? id,
            isDefault: false,
            model: nil,
            accentColorHex: nil,
            hasAvatar: false,
            avatarETag: nil,
            hasBotInbox: true,
            counts: .zero,
            lastMessageAt: nil
        )
    }
}
