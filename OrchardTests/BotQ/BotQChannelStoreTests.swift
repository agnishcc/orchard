import XCTest
@testable import Orchard

@MainActor
final class BotQChannelStoreTests: XCTestCase {
    // MARK: - Channels

    func testSlugs() {
        XCTAssertEqual(BotQChannel.slug(for: "  Card  Spend! "), "card-spend")
        XCTAssertEqual(BotQChannel.slug(for: "a_b"), "a_b")
        XCTAssertNil(BotQChannel.slug(for: "🎉"))
        XCTAssertNil(BotQChannel.slug(for: ""))
        let long = BotQChannel.slug(for: String(repeating: "word ", count: 20))
        XCTAssertLessThanOrEqual(long?.utf8.count ?? .max, 32)
        XCTAssertTrue(BotQValidation.isValidKind(long ?? ""))
    }

    func testNamesAreUniqueBySlug() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let spend = try store.createChannel(name: "Card Spend", botID: "helper")
        let other = try store.createChannel(name: "Other", botID: "helper")

        XCTAssertThrowsError(try store.createChannel(name: "card-spend", botID: "helper")) {
            XCTAssertEqual($0 as? BotQChannelError, .duplicateName("Card Spend"))
        }
        XCTAssertThrowsError(try store.updateChannel(id: other.id, name: "CARD SPEND", botID: "helper"))
        XCTAssertThrowsError(try store.createChannel(name: "!!!", botID: "helper")) {
            XCTAssertEqual($0 as? BotQChannelError, .invalidName)
        }
        XCTAssertNoThrow(try store.updateChannel(id: spend.id, name: "card spend", botID: "helper"))
    }

    func testOldNameStillWorksAfterRenameUntilReused() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "Spend", botID: "helper")
        try store.updateChannel(id: channel.id, name: "Purchases", botID: "helper")
        XCTAssertEqual(store.channel(named: "spend")?.id, channel.id)

        let replacement = try store.createChannel(name: "Spend", botID: "external-bot")
        XCTAssertEqual(store.channel(named: "spend")?.id, replacement.id)
        XCTAssertEqual(store.channel(named: "purchases")?.id, channel.id)
    }

    func testDeletingChannelMovesOrDeletesMessages() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let kept = try store.createChannel(name: "Kept", botID: "helper")
        let dropped = try store.createChannel(name: "Dropped", botID: "helper")
        try store.add(text: "keep me", channelID: kept.id)
        try store.add(text: "drop me", channelID: dropped.id)

        try store.deleteChannel(id: kept.id, keepingMessages: true)
        try store.deleteChannel(id: dropped.id, keepingMessages: false)

        XCTAssertTrue(store.channels.isEmpty)
        XCTAssertEqual(store.unassignedMessages.map(\.text), ["keep me"])
        XCTAssertEqual(store.unassignedMessages.first?.requestedChannel, "Kept")
    }

    // MARK: - Unassigned

    func testUnknownChannelIsKeptAndNotSentUntilMoved() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let message = try store.add(text: "hello", channelName: " New  Place ")
        XCTAssertNil(message.channelID)
        XCTAssertEqual(message.requestedChannel, "New Place")

        // Creating the channel doesn't claim the message by itself.
        let channel = try store.createChannel(name: "New Place", botID: "helper")
        let untouched = await store.sync()
        XCTAssertEqual(untouched, BotQSyncSummary())
        XCTAssertTrue(fixture.recorder.sent.isEmpty)

        try store.moveMessages(ids: [message.id], to: channel.id)
        let summary = await store.sync()
        XCTAssertEqual(summary.sentCount, 1)
        XCTAssertEqual(store.waitingCount, 0)
    }

    // MARK: - Sending

    func testSyncCombinesMessagesAndUsesChannelRoute() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "Card Spend", botID: "helper")
        try store.add(text: "first", channelID: channel.id, createdAt: Date(timeIntervalSince1970: 1))
        try store.add(text: "second", channelID: channel.id, createdAt: Date(timeIntervalSince1970: 2))

        let summary = await store.sync(channelID: channel.id)

        XCTAssertEqual(summary.sentCount, 2)
        XCTAssertFalse(summary.hadFailures)
        let sent = try XCTUnwrap(fixture.recorder.sent.first)
        XCTAssertEqual(fixture.recorder.sent.count, 1)
        XCTAssertEqual(sent.path, "/v1/profiles/helper/messages")
        XCTAssertEqual(sent.kind, "card-spend")
        XCTAssertEqual(sent.from, "orchard")
        let first = try XCTUnwrap(sent.body.range(of: "first"))
        let second = try XCTUnwrap(sent.body.range(of: "second"))
        XCTAssertLessThan(first.lowerBound, second.lowerBound)
        XCTAssertEqual(fixture.makeChannelStore().waitingCount, 0)
    }

    func testSyncingOneChannelLeavesOthers() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let one = try store.createChannel(name: "One", botID: "helper")
        let two = try store.createChannel(name: "Two", botID: "external-bot")
        try store.add(text: "a", channelID: one.id)
        try store.add(text: "b", channelID: two.id)

        _ = await store.sync(channelID: one.id)

        XCTAssertEqual(fixture.recorder.sent.map(\.path), ["/v1/profiles/helper/messages"])
        XCTAssertEqual(store.waitingMessages(in: two.id).count, 1)
    }

    func testRemappingRedirectsUnsentMessages() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "News", botID: "helper")
        try store.add(text: "a", channelID: channel.id)
        try store.updateChannel(id: channel.id, name: "News", botID: "external-bot")

        _ = await store.sync()

        XCTAssertEqual(fixture.recorder.sent.map(\.path), ["/v1/profiles/external-bot/messages"])
    }

    // MARK: - Frozen batches

    func testAmbiguousFailureRetriesTheSameBatchAfterRelaunch() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "News", botID: "helper")
        let message = try store.add(text: "original", channelID: channel.id)

        fixture.recorder.script(.networkError(.timedOut))
        let failed = await store.sync()
        XCTAssertEqual(failed.sentCount, 0)
        XCTAssertEqual(failed.failedCount, 1)
        XCTAssertTrue(store.isLocked(message.id))
        XCTAssertThrowsError(try store.updateMessage(id: message.id, text: "changed"))
        XCTAssertThrowsError(try store.deleteMessage(id: message.id))
        XCTAssertThrowsError(try store.deleteChannel(id: channel.id, keepingMessages: true)) {
            XCTAssertEqual($0 as? BotQChannelError, .channelBusy)
        }

        // Neither a remap, a new message nor a relaunch may change the pending send.
        try store.updateChannel(id: channel.id, name: "News", botID: "external-bot")
        try store.add(text: "later", channelID: channel.id)
        let relaunched = fixture.makeChannelStore()
        let summary = await relaunched.sync()

        XCTAssertEqual(summary.sentCount, 2)
        let sent = fixture.recorder.sent
        XCTAssertEqual(sent.count, 3)
        XCTAssertEqual(sent[0], sent[1])
        XCTAssertNotNil(sent[0].idempotencyKey)
        XCTAssertEqual(sent[2].path, "/v1/profiles/external-bot/messages")
        XCTAssertNotEqual(sent[2].idempotencyKey, sent[0].idempotencyKey)
        XCTAssertFalse(sent[2].body.contains("original"))
        XCTAssertEqual(relaunched.waitingCount, 0)
    }

    func testServerErrorsKeepTheBatchFrozen() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "News", botID: "helper")
        try store.add(text: "a", channelID: channel.id)

        fixture.recorder.script(.status(502))
        _ = await store.sync()

        XCTAssertEqual(store.unconfirmedBatches(in: channel.id).count, 1)
    }

    func testRejectionUnfreezesTheBatch() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "News", botID: "helper")
        let message = try store.add(text: "a", channelID: channel.id)

        fixture.recorder.script(.status(404))
        let summary = await store.sync()

        XCTAssertEqual(summary.failedCount, 1)
        XCTAssertTrue(store.unconfirmedBatches(in: channel.id).isEmpty)
        XCTAssertEqual(store.waitingMessages(in: channel.id).first?.lastError, "refused")
        XCTAssertNoThrow(try store.updateMessage(id: message.id, text: "b"))
    }

    func testRejectionAfterAnAmbiguousAttemptStaysFrozen() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "News", botID: "helper")
        let message = try store.add(text: "a", channelID: channel.id)

        fixture.recorder.script(.networkError(.networkConnectionLost), .status(404))
        _ = await store.sync()
        _ = await store.sync()

        let batch = try XCTUnwrap(store.unconfirmedBatches(in: channel.id).first)
        XCTAssertEqual(batch.attempts, 2)
        try store.releaseBatch(id: batch.id)
        XCTAssertFalse(store.isLocked(message.id))
        XCTAssertEqual(store.waitingCount, 1)
    }

    func testSyncWithoutConnectionSendsAndFreezesNothing() async throws {
        let fixture = BotQFixture(connected: false)
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "News", botID: "helper")
        try store.add(text: "a", channelID: channel.id)

        let summary = await store.sync()

        XCTAssertEqual(summary.failedCount, 1)
        XCTAssertTrue(summary.hadFailures)
        XCTAssertTrue(store.unconfirmedBatches(in: channel.id).isEmpty)
        XCTAssertTrue(fixture.recorder.sent.isEmpty)
    }

    // MARK: - Batching

    func testBatchesSplitAtTheLimit() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "News", botID: "helper")
        for index in 0..<3 {
            try store.add(
                text: String(repeating: "x", count: 25_000),
                channelID: channel.id,
                createdAt: Date(timeIntervalSince1970: TimeInterval(index))
            )
        }

        let summary = await store.sync()

        XCTAssertEqual(summary.sentCount, 3)
        XCTAssertEqual(fixture.recorder.sent.count, 2)
        for sent in fixture.recorder.sent {
            XCTAssertLessThanOrEqual(sent.body.utf8.count, 61_440)
        }
    }

    func testOversizedMessageIsReportedAndOthersStillSend() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let store = fixture.makeChannelStore()
        let channel = try store.createChannel(name: "News", botID: "helper")
        let huge = try store.add(text: String(repeating: "x", count: 70_000), channelID: channel.id)
        try store.add(text: "small", channelID: channel.id)

        let summary = await store.sync()

        XCTAssertTrue(store.isOversized(huge))
        XCTAssertEqual(summary.sentCount, 1)
        XCTAssertEqual(summary.failedCount, 1)
        XCTAssertEqual(store.waitingMessages(in: channel.id).map(\.id), [huge.id])
        XCTAssertNotNil(store.waitingMessages(in: channel.id).first?.lastError)
    }

    // MARK: - Damaged storage

    func testCorruptFileIsNeverOverwritten() async throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        let damaged = Data("{\"channels\": [".utf8)
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        try damaged.write(to: fixture.channelsFile)

        let store = fixture.makeChannelStore()
        XCTAssertEqual(store.storageError, .corrupt)
        XCTAssertThrowsError(try store.add(text: "a", channelName: "News"))
        XCTAssertThrowsError(try store.createChannel(name: "News", botID: "helper"))
        let summary = await store.sync()
        XCTAssertTrue(summary.hadFailures)
        XCTAssertEqual(try Data(contentsOf: fixture.channelsFile), damaged)

        try store.setAsideDamagedFile()
        XCTAssertNil(store.storageError)
        XCTAssertNoThrow(try store.add(text: "a", channelName: "News"))
        let names = try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path)
        let copy = try XCTUnwrap(names.first { $0.hasPrefix("channels-damaged-") })
        XCTAssertEqual(try Data(contentsOf: fixture.directory.appendingPathComponent(copy)), damaged)
    }

    func testUnreadableFileIsRetriedAndCannotBeSetAside() throws {
        let fixture = BotQFixture()
        defer { fixture.cleanUp() }
        // A folder in the file's place exists but can't be read as a file.
        try FileManager.default.createDirectory(at: fixture.channelsFile, withIntermediateDirectories: true)

        let store = fixture.makeChannelStore()
        XCTAssertEqual(store.storageError, .unreadable)
        XCTAssertThrowsError(try store.add(text: "a", channelName: "News"))
        try store.setAsideDamagedFile()
        XCTAssertEqual(store.storageError, .unreadable)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.channelsFile.path))

        try FileManager.default.removeItem(at: fixture.channelsFile)
        let document = BotQChannelsDocument(channels: [BotQChannel(name: "News", botID: "helper")])
        try JSONEncoder().encode(document).write(to: fixture.channelsFile)
        store.reload()
        XCTAssertNil(store.storageError)
        XCTAssertEqual(store.channels.map(\.name), ["News"])
    }
}
