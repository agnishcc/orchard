import Foundation
import XCTest
@testable import Orchard

@MainActor
final class BotQInMemoryTokenStore: BotQTokenStoring {
    var value: String = ""
    var shouldFailWrite = false

    func readToken() -> String { value }

    func writeToken(_ token: String) -> Bool {
        guard !shouldFailWrite else { return false }
        value = token
        return true
    }
}

@MainActor
final class BotQSettingsTests: XCTestCase {
    private func makeFixture() -> (defaults: UserDefaults, suiteName: String, tokenStore: BotQInMemoryTokenStore) {
        let suiteName = "com.orchard.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName, BotQInMemoryTokenStore())
    }

    func testDefaultsAndPersistence() {
        let (defaults, suiteName, tokenStore) = makeFixture()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = BotQSettings(defaults: defaults, tokenStore: tokenStore)

        XCTAssertEqual(store.theme, .amber)
        XCTAssertEqual(store.effectiveSender, "orchard")
        XCTAssertFalse(store.autoSyncChannels)
        XCTAssertNil(store.connection)
        XCTAssertEqual(store.serverAddress, "")

        store.theme = .coral
        store.defaultSender = "  My-Phone  "
        store.autoSyncChannels = true
        XCTAssertEqual(store.defaultSender, "my-phone")

        XCTAssertTrue(store.saveConnection(address: "botq.example.com/", token: "secret-token"))
        XCTAssertEqual(store.connection?.baseURL.absoluteString, "https://botq.example.com")
        XCTAssertEqual(store.connection?.apiToken, "secret-token")

        let reloaded = BotQSettings(defaults: defaults, tokenStore: tokenStore)
        XCTAssertEqual(reloaded.theme, .coral)
        XCTAssertTrue(reloaded.autoSyncChannels)
        XCTAssertEqual(reloaded.connection?.baseURL.absoluteString, "https://botq.example.com")
        XCTAssertEqual(reloaded.connection?.apiToken, "secret-token")

        XCTAssertTrue(reloaded.disconnect())
        XCTAssertNil(reloaded.connection)
        XCTAssertEqual(tokenStore.value, "")
    }

    func testInvalidSenderFallsBack() {
        let (defaults, suiteName, tokenStore) = makeFixture()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = BotQSettings(defaults: defaults, tokenStore: tokenStore)
        store.defaultSender = "not valid"
        XCTAssertEqual(store.effectiveSender, BotQSettings.fallbackSender)
    }

    func testTokenLockedAtLaunchIsReadLater() {
        let (defaults, suiteName, tokenStore) = makeFixture()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        BotQSettings(defaults: defaults, tokenStore: tokenStore)
            .saveConnection(address: "https://botq.example.com", token: "secret-token")

        tokenStore.value = ""
        let launchedLocked = BotQSettings(defaults: defaults, tokenStore: tokenStore)
        XCTAssertNil(launchedLocked.resolveConnection())
        tokenStore.value = "secret-token"
        XCTAssertEqual(launchedLocked.resolveConnection()?.apiToken, "secret-token")
    }
}
