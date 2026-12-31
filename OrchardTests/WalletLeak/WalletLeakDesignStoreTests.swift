import CryptoKit
import Foundation
import UIKit
import XCTest
@testable import Orchard

@MainActor
final class WalletLeakDesignStoreTests: XCTestCase {
    private let server = EmilyFakeServer.shared
    private var directory = URL(fileURLWithPath: "/")
    private let logo = WalletLeakDesignStoreTests.svg("#112233", width: 40, height: 10)
    private let card = WalletLeakDesignStoreTests.svg("#ff0000", width: 856, height: 540)

    override func setUp() async throws {
        server.reset()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("walletleak-designs-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private nonisolated static func svg(_ colour: String, width: Int, height: Int) -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(width) \(height)">\
        <rect width="\(width)" height="\(height)" fill="\(colour)"/></svg>
        """
    }

    private func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// One bank with one card, and no networks.
    private func offer(card: String, cardHash: String? = nil) {
        let logoFile = #"{"path":"banks/north.svg","sha256":"\#(hash(logo))"}"#
        server.on("GET resources", .json("""
            {"banks":[{"id":"north","name":"North Bank","logo":\(logoFile),"logo_dark":\(logoFile),"prefixes":["411111"]}],
             "networks":[],
             "cards":[{"id":"north-gold","bank_id":"north","name":"Gold","ink":"light",
                       "background":{"path":"cards/north-gold.svg","sha256":"\(cardHash ?? hash(card))"}}]}
            """))
        server.on("GET resources/files/banks/north.svg", .svg(logo))
        server.on("GET resources/files/cards/north-gold.svg", .svg(card))
    }

    private func makeStore(connection: EmilyConnection? = EmilyFixtures.connection) -> WalletLeakDesignStore {
        WalletLeakDesignStore(directory: directory, client: EmilyMockURLProtocol.makeClient()) { connection }
    }

    private func savedFiles() -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
    }

    func testDownloadsEverythingOnceAndKeepsIt() async throws {
        offer(card: card)
        let store = makeStore()
        XCTAssertNil(store.catalogue)
        await store.refreshIfDue()
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.catalogue?.bank(forNumber: "4111111111111111")?.name, "North Bank")
        XCTAssertEqual(store.catalogue?.design("north-gold", ofBank: "north")?.name, "Gold")
        XCTAssertEqual(savedFiles(), ["catalogue.json", "\(hash(logo)).svg", "\(hash(card)).svg"])
        XCTAssertEqual(server.requests.count, 3)
        XCTAssertEqual(server.requests.first?.headers["Authorization"], "Bearer test-token")

        // Checked a moment ago, so a relaunch asks for nothing.
        let relaunched = makeStore()
        XCTAssertEqual(relaunched.catalogue, store.catalogue)
        await relaunched.refreshIfDue()
        XCTAssertEqual(server.requests.count, 3)

        // A day later only the list is asked for, because no file has changed.
        await relaunched.refreshIfDue(now: Date.now.addingTimeInterval(25 * 60 * 60))
        XCTAssertEqual(server.requests.count, 4)
    }

    func testChangedDesignReplacesTheOldOne() async throws {
        offer(card: card)
        let store = makeStore()
        await store.refreshNow()

        let redrawn = Self.svg("#00ff00", width: 856, height: 540)
        offer(card: redrawn)
        await store.refreshNow()
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(savedFiles(), ["catalogue.json", "\(hash(logo)).svg", "\(hash(redrawn)).svg"])
        XCTAssertEqual(server.requests("GET resources/files/banks/north.svg").count, 1)
        XCTAssertEqual(store.catalogue?.cards.first?.background.sha256, hash(redrawn))
    }

    func testFailedDownloadKeepsTheOldSet() async throws {
        offer(card: card)
        let store = makeStore()
        await store.refreshNow()
        let before = store.catalogue

        server.on("GET resources", .networkError(.notConnectedToInternet))
        await store.refreshNow()
        XCTAssertNotNil(store.errorMessage)
        XCTAssertEqual(store.catalogue, before)

        // The file isn't what the list promised.
        offer(card: card, cardHash: hash("something else"))
        await store.refreshNow()
        XCTAssertEqual(store.errorMessage, EmilyError.unreadableResponse.localizedDescription)
        XCTAssertEqual(store.catalogue, before)
        XCTAssertEqual(savedFiles(), ["catalogue.json", "\(hash(logo)).svg", "\(hash(card)).svg"])
    }

    func testHashThatIsNotAHashIsRefused() async throws {
        offer(card: card, cardHash: "../../escape")
        let store = makeStore()
        await store.refreshNow()
        XCTAssertNotNil(store.errorMessage)
        XCTAssertNil(store.catalogue)
        XCTAssertEqual(server.requests.count, 1)
    }

    func testDoesNothingWithoutAServer() async throws {
        let store = makeStore(connection: nil)
        await store.refreshIfDue()
        XCTAssertNil(store.errorMessage)
        XCTAssertNil(store.catalogue)
        XCTAssertTrue(server.requests.isEmpty)
    }

    func testDamagedListIsReplacedOnlyWhenAsked() async throws {
        offer(card: card)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("catalogue.json")
        try Data("damaged".utf8).write(to: file)

        let store = makeStore()
        XCTAssertEqual(store.storageError, .corrupt)
        await store.refreshIfDue()
        XCTAssertEqual(try Data(contentsOf: file), Data("damaged".utf8))
        XCTAssertTrue(server.requests.isEmpty)

        await store.refreshNow()
        XCTAssertNil(store.storageError)
        XCTAssertNotNil(store.catalogue)
        XCTAssertTrue(savedFiles().contains { $0.hasPrefix("catalogue-damaged-") })
    }

    func testDrawsADesignAndKeepsThePicture() async throws {
        offer(card: card)
        let store = makeStore()
        await store.refreshNow()
        let file = try XCTUnwrap(store.catalogue?.cards.first?.background)
        XCTAssertNil(store.image(file))
        await store.load([file])
        let image = try XCTUnwrap(store.image(file)?.cgImage)
        XCTAssertEqual(image.width, 1200)
        XCTAssertEqual(image.height, 757)
        XCTAssertTrue(savedFiles().contains("\(hash(card)).png"))

        let relaunched = makeStore()
        await relaunched.load([file])
        XCTAssertNotNil(relaunched.image(file))
    }
}
