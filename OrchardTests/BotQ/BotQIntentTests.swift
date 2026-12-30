import XCTest
@testable import Orchard

@MainActor
final class BotQIntentTests: XCTestCase {
    func testIntentsStayInTheBackground() {
        XCTAssertFalse(AddToChannelIntent.openAppWhenRun)
        XCTAssertFalse(SyncChannelIntent.openAppWhenRun)
    }

    func testAddMatchesChannelLoosely() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "Card Spend", botID: "helper")

        _ = try AddToChannelIntent.execute(message: "a", channel: "card spend ", store: store)

        XCTAssertEqual(store.waitingMessages(in: channel.id).map(\.text), ["a"])
        XCTAssertTrue(fixture.recorder.sent.isEmpty)
    }

    func testAddKeepsUnknownChannelName() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()

        let result = try AddToChannelIntent.execute(message: "a", channel: "Groceries", store: store)

        XCTAssertTrue(result.contains("Groceries"))
        XCTAssertEqual(store.unassignedMessages.first?.requestedChannel, "Groceries")
    }

    func testAddRejectsEmptyMessage() {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        XCTAssertThrowsError(try AddToChannelIntent.execute(message: "  ", channel: "News", store: store)) {
            XCTAssertTrue($0 is BotQIntentError)
        }
        XCTAssertEqual(store.waitingCount, 0)
    }

    func testSyncOneOrAll() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let one = try store.createChannel(name: "One", botID: "helper")
        let two = try store.createChannel(name: "Two", botID: "helper")
        try store.add(text: "a", channelID: one.id)
        try store.add(text: "b", channelID: two.id)

        _ = try await SyncChannelIntent.execute(channel: "one", store: store)
        XCTAssertEqual(store.waitingCount, 1)
        _ = try await SyncChannelIntent.execute(channel: nil, store: store)
        XCTAssertEqual(store.waitingCount, 0)
        // Nothing waiting is not an error.
        _ = try await SyncChannelIntent.execute(channel: "", store: store)
    }

    func testSyncThrowsForUnknownChannelAndTotalFailure() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "One", botID: "helper")
        try store.add(text: "a", channelID: channel.id)

        do {
            _ = try await SyncChannelIntent.execute(channel: "Missing", store: store)
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error is BotQIntentError)
        }

        fixture.recorder.script(.status(400))
        do {
            _ = try await SyncChannelIntent.execute(channel: nil, store: store)
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error is BotQIntentError)
        }
        XCTAssertEqual(store.waitingCount, 1)
    }
}
