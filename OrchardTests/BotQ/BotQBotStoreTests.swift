import UIKit
import XCTest
@testable import Orchard

@MainActor
final class BotQBotStoreTests: XCTestCase {
    private let profiles = [
        BotQFixture.profile("helper", type: .hermes, name: "Helper"),
        BotQFixture.profile("external-bot", type: .external),
        BotQFixture.profile("stray", type: .unregistered),
    ]

    func testFirstFetchAddsOnlyHermesBots() {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeBotStore()
        store.reconcile(with: [])
        XCTAssertTrue(store.bots.isEmpty)
        store.reconcile(with: profiles)
        XCTAssertEqual(store.bots.map(\.id), ["helper"])
        XCTAssertEqual(store.bot(for: "helper")?.name, "Helper")
    }

    func testLaterFetchesNeitherAddNorRestoreBots() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeBotStore()
        store.reconcile(with: profiles)
        try store.remove(id: "helper")

        let relaunched = fixture.makeBotStore()
        relaunched.reconcile(with: profiles + [BotQFixture.profile("second", type: .hermes)])
        XCTAssertTrue(relaunched.bots.isEmpty)
    }

    func testAddEditAndTypeRefresh() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeBotStore()
        store.reconcile(with: profiles)
        var bot = BotQBot(profile: profiles[2])
        bot.name = "My Bot"
        bot.icon = .symbol(name: "star.fill", colorHex: "#0077CC")
        try store.save(bot)
        store.reconcile(with: [BotQFixture.profile("stray", type: .external)])

        let saved = try XCTUnwrap(fixture.makeBotStore().bot(for: "stray"))
        XCTAssertEqual(saved.name, "My Bot")
        XCTAssertEqual(saved.icon, bot.icon)
        XCTAssertEqual(saved.type, .external)
    }

    func testPhotoIsDownsizedAndRemovedWithItsBot() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeBotStore()
        store.reconcile(with: profiles)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let large = UIGraphicsImageRenderer(size: CGSize(width: 1_200, height: 800), format: format)
            .pngData { context in
                UIColor.systemBlue.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 800))
            }
        let png = try XCTUnwrap(BotQBotStore.iconPNG(from: large))
        XCTAssertEqual(UIImage(data: png)?.size, CGSize(width: 256, height: 256))
        XCTAssertNil(BotQBotStore.iconPNG(from: Data("not an image".utf8)))

        var bot = try XCTUnwrap(store.bot(for: "helper"))
        bot.icon = try store.storePhoto(png)
        try store.save(bot)
        guard case .photo(let fileName) = bot.icon else { return XCTFail("Expected a photo icon") }
        XCTAssertNotNil(store.photo(named: fileName))

        try store.remove(id: "helper")
        XCTAssertNil(store.photo(named: fileName))
    }

    func testCorruptFileIsNotReplacedByAFetch() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let file = fixture.directory.appendingPathComponent("bots.json")
        let damaged = Data("nope".utf8)
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        try damaged.write(to: file)

        let store = fixture.makeBotStore()
        store.reconcile(with: profiles)
        XCTAssertEqual(store.storageError, .corrupt)
        XCTAssertEqual(try Data(contentsOf: file), damaged)

        try store.setAsideDamagedFile()
        store.reconcile(with: profiles)
        XCTAssertEqual(store.bots.map(\.id), ["helper"])
    }
}
