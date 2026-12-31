import CryptoKit
import Foundation
import XCTest
@testable import Orchard

/// Stands in for the Keychain and Face ID.
private actor WalletLeakFakeVault: WalletLeakKeyVault {
    private(set) var saved: Data?
    private(set) var prompts = 0
    private var failure: WalletLeakError?

    init(saved: Data? = nil) {
        self.saved = saved
    }

    func key(reason: String, createIfMissing: Bool) async throws -> Data {
        prompts += 1
        if let failure { throw failure }
        if let saved { return saved }
        guard createIfMissing else { throw WalletLeakError.keyMissing }
        let new = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        saved = new
        return new
    }

    func fail(with error: WalletLeakError?) {
        failure = error
    }

    func loseKey() {
        saved = nil
    }
}

@MainActor
final class WalletLeakTests: XCTestCase {
    private let password = "correct horse"

    private func withDirectory(_ body: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("walletleak-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory)
    }

    private func withStore(
        _ body: (WalletLeakStore, WalletLeakFakeVault, URL) async throws -> Void
    ) async throws {
        try await withDirectory { directory in
            let vault = WalletLeakFakeVault()
            let store = WalletLeakStore(directory: directory, vault: vault)
            store.setShowing(true)
            try await body(store, vault, directory)
        }
    }

    /// A published test number, not a real card.
    private func card(
        _ bank: String = "Test Bank",
        number: String = "4111111111111111",
        cvv: String = "739"
    ) -> WalletLeakContents {
        WalletLeakContents(
            id: UUID(),
            bank: bank,
            nickname: "Everyday",
            network: .visa,
            style: .navy,
            bankID: "test-bank",
            designID: "test-bank-gold",
            details: WalletLeakDetails(number: number, expiry: "08/31", cvv: cvv, holder: "Asha Example")
        )
    }

    private func assertThrows(
        _ expected: WalletLeakError,
        line: UInt = #line,
        _ action: () async throws -> Void
    ) async {
        do {
            try await action()
            XCTFail("Expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? WalletLeakError, expected, line: line)
        }
    }

    // MARK: - Encryption

    func testFileHoldsNoDetails() async throws {
        try await withStore { store, _, directory in
            try await store.unlock()
            let saved = card()
            try store.save(saved)

            let data = try Data(contentsOf: directory.appendingPathComponent("cards.json"))
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertTrue(text.contains("Test Bank"))
            XCTAssertTrue(text.contains("1111"))
            // Quoted where random bytes could spell the same thing by chance.
            for secret in ["11111", #""739""#, #""cvv""#, "08/31", #"08\/31"#, "Asha Example"] {
                XCTAssertFalse(text.contains(secret), secret)
            }

            XCTAssertEqual(store.cards.map(\.lastFour), ["1111"])
            XCTAssertEqual(try store.contents(of: store.cards[0]), saved)
        }
    }

    func testDetailsOpenOnlyForTheirOwnCardAndKey() throws {
        let key = SymmetricKey(size: .bits256)
        let first = try WalletLeakCipher.seal(card("One"), with: key)
        let second = try WalletLeakCipher.seal(card("Two"), with: key)
        let swapped = WalletLeakCard(
            id: first.id,
            bank: first.bank,
            nickname: first.nickname,
            network: first.network,
            style: first.style,
            bankID: first.bankID,
            designID: first.designID,
            lastFour: first.lastFour,
            sealed: second.sealed
        )
        XCTAssertNoThrow(try WalletLeakCipher.open(first, with: key))
        XCTAssertThrowsError(try WalletLeakCipher.open(swapped, with: key))
        XCTAssertThrowsError(try WalletLeakCipher.open(first, with: SymmetricKey(size: .bits256)))
    }

    func testSealingTwiceNeverRepeats() throws {
        let key = SymmetricKey(size: .bits256)
        let contents = card()
        XCTAssertNotEqual(
            try WalletLeakCipher.seal(contents, with: key).sealed,
            try WalletLeakCipher.seal(contents, with: key).sealed
        )
    }

    // MARK: - Locking

    func testLockedStoreShowsTheStackButNoDetails() async throws {
        try await withStore { store, vault, directory in
            try await store.unlock()
            try store.save(card())

            let relaunched = WalletLeakStore(directory: directory, vault: vault)
            XCTAssertFalse(relaunched.isUnlocked)
            let saved = try XCTUnwrap(relaunched.cards.first)
            XCTAssertEqual(saved.bank, "Test Bank")
            await assertThrows(.locked) { _ = try relaunched.contents(of: saved) }
            await assertThrows(.locked) { try relaunched.save(self.card()) }
            await assertThrows(.locked) { try relaunched.delete(id: saved.id) }

            relaunched.setShowing(true)
            try await relaunched.unlock()
            XCTAssertEqual(try relaunched.contents(of: saved).details.cvv, "739")
        }
    }

    func testAsksOnceWhileUnlocked() async throws {
        try await withStore { store, vault, _ in
            try await store.unlock()
            try await store.unlock()
            var prompts = await vault.prompts
            XCTAssertEqual(prompts, 1)
            try await store.unlock(askAgain: true)
            prompts = await vault.prompts
            XCTAssertEqual(prompts, 2)
        }
    }

    func testFailedFaceIDStaysLocked() async throws {
        try await withStore { store, vault, _ in
            for failure in [WalletLeakError.cancelled, .faceIDFailed, .faceIDLockedOut] {
                await vault.fail(with: failure)
                await assertThrows(failure) { try await store.unlock() }
                XCTAssertFalse(store.isUnlocked)
                XCTAssertFalse(store.isAuthenticating)
                XCTAssertFalse(store.isKeyMissing)
            }
        }
    }

    func testRelocksAMinuteAfterLeaving() async throws {
        try await withStore { store, _, _ in
            let start = ContinuousClock.now
            try await store.unlock()

            store.setShowing(false, at: start)
            store.setShowing(true, at: start.advanced(by: .seconds(59)))
            XCTAssertTrue(store.isUnlocked)

            // Each time away is counted on its own.
            store.setShowing(false, at: start.advanced(by: .seconds(70)))
            store.lockIfOverdue(at: start.advanced(by: .seconds(129)))
            XCTAssertTrue(store.isUnlocked)
            store.lockIfOverdue(at: start.advanced(by: .seconds(130)))
            XCTAssertFalse(store.isUnlocked)
        }
    }

    func testUnlockingFromSettingsAlsoRelocks() async throws {
        try await withStore { store, _, _ in
            store.setShowing(false)
            try await store.unlock()
            XCTAssertTrue(store.isUnlocked)
            store.lockIfOverdue(at: ContinuousClock.now.advanced(by: .seconds(61)))
            XCTAssertFalse(store.isUnlocked)
        }
    }

    // MARK: - Lost keys and damaged files

    func testLostKeyIsNeverReplacedWhileCardsNeedIt() async throws {
        try await withStore { store, vault, directory in
            try await store.unlock()
            try store.save(card())
            let backup = try await store.exportBackup(password: password)
            let before = try Data(contentsOf: directory.appendingPathComponent("cards.json"))

            await vault.loseKey()
            let relaunched = WalletLeakStore(directory: directory, vault: vault)
            relaunched.setShowing(true)
            await assertThrows(.keyMissing) { try await relaunched.unlock() }
            XCTAssertTrue(relaunched.isKeyMissing)
            XCTAssertFalse(relaunched.isUnlocked)
            let saved = await vault.saved
            XCTAssertNil(saved)
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("cards.json")), before)

            try relaunched.startFresh()
            XCTAssertFalse(relaunched.isKeyMissing)
            XCTAssertTrue(relaunched.cards.isEmpty)
            let summary = try await relaunched.importBackup(backup, password: password)
            XCTAssertEqual(summary, WalletLeakImportSummary(added: 1, alreadyHere: 0))
            XCTAssertEqual(try relaunched.contents(of: relaunched.cards[0]).details.number, "4111111111111111")
        }
    }

    func testAnotherKeyCountsAsMissing() async throws {
        try await withStore { store, _, directory in
            try await store.unlock()
            try store.save(card())
            let other = WalletLeakFakeVault(saved: Data(repeating: 7, count: 32))
            let relaunched = WalletLeakStore(directory: directory, vault: other)
            await assertThrows(.keyMissing) { try await relaunched.unlock() }
            XCTAssertTrue(relaunched.isKeyMissing)
            XCTAssertFalse(relaunched.isUnlocked)
        }
    }

    func testDamagedFileIsNeverOverwritten() async throws {
        try await withDirectory { directory in
            let file = directory.appendingPathComponent("cards.json")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("damaged".utf8).write(to: file)

            let store = WalletLeakStore(directory: directory, vault: WalletLeakFakeVault())
            XCTAssertEqual(store.storageError, .corrupt)
            do {
                try await store.unlock()
                XCTFail("Unlocked without knowing which cards are saved")
            } catch {
                XCTAssertEqual(error as? JSONFileError, .corrupt)
            }
            XCTAssertEqual(try Data(contentsOf: file), Data("damaged".utf8))

            try store.startFresh()
            XCTAssertNil(store.storageError)
            try await store.unlock()
            try store.save(card())
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2)
        }
    }

    func testStartFreshDoesNothingToAWorkingWallet() async throws {
        try await withStore { store, _, _ in
            try await store.unlock()
            try store.save(card())
            try store.startFresh()
            XCTAssertEqual(store.cards.count, 1)
        }
    }

    // MARK: - Editing

    func testEditReorderAndDelete() async throws {
        try await withStore { store, vault, directory in
            try await store.unlock()
            let cards = ["One", "Two", "Three"].map { card($0) }
            try cards.forEach(store.save)
            XCTAssertEqual(store.cards.map(\.bank), ["One", "Two", "Three"])

            var edited = cards[1]
            edited.bank = "Second"
            edited.details.number = "378282246310005"
            try store.save(edited)
            XCTAssertEqual(store.cards.map(\.bank), ["One", "Second", "Three"])
            XCTAssertEqual(store.cards[1].lastFour, "0005")

            try store.reorder([cards[2].id, cards[0].id, cards[1].id])
            try store.delete(id: cards[0].id)
            await assertThrows(.cardNotFound) { try store.delete(id: cards[0].id) }

            let relaunched = WalletLeakStore(directory: directory, vault: vault)
            XCTAssertEqual(relaunched.cards.map(\.bank), ["Three", "Second"])
        }
    }

    func testRefusesUnusableCards() async throws {
        try await withStore { store, _, _ in
            try await store.unlock()
            var bad = card("")
            await assertThrows(.bankMissing) { try store.save(bad) }
            for number in ["", "41111111111", "41111111111111111111", "4111 1111 1111 1111"] {
                bad = card(number: number)
                await assertThrows(.invalidNumber) { try store.save(bad) }
            }
            bad = card(cvv: "12")
            await assertThrows(.invalidCVV) { try store.save(bad) }
            bad = card()
            bad.details.expiry = "13/30"
            await assertThrows(.invalidExpiry) { try store.save(bad) }
            XCTAssertTrue(store.cards.isEmpty)

            var sparse = card()
            sparse.details = WalletLeakDetails(number: "4111111111111111", expiry: "", cvv: "", holder: "")
            try store.save(sparse)
            XCTAssertEqual(store.cards.count, 1)
        }
    }

    func testCardsSavedBeforeDesignsStillOpen() async throws {
        try await withStore { store, vault, directory in
            try await store.unlock()
            var plain = card()
            plain.bankID = nil
            plain.designID = nil
            try store.save(plain)
            // An empty optional isn't written, so this is what older versions saved.
            let text = try String(contentsOf: directory.appendingPathComponent("cards.json"), encoding: .utf8)
            XCTAssertFalse(text.contains("bankID"))
            XCTAssertFalse(text.contains("designID"))

            let relaunched = WalletLeakStore(directory: directory, vault: vault)
            XCTAssertNil(relaunched.storageError)
            relaunched.setShowing(true)
            try await relaunched.unlock()
            XCTAssertEqual(try relaunched.contents(of: relaunched.cards[0]), plain)
        }
    }

    // MARK: - Backups

    func testBackupRestoresEverythingOnce() async throws {
        try await withStore { store, vault, _ in
            try await store.unlock()
            let cards = [card("One"), card("Two", number: "378282246310005", cvv: "1234")]
            try cards.forEach(store.save)
            let backup = try await store.exportBackup(password: password)
            let prompts = await vault.prompts
            XCTAssertEqual(prompts, 2, "Exporting always asks for Face ID")

            let text = String(decoding: backup, as: UTF8.self)
            for hidden in [#""One""#, #""1111""#, #""739""#, "Asha Example"] {
                XCTAssertFalse(text.contains(hidden), hidden)
            }

            try await self.withStore { other, _, _ in
                let first = try await other.importBackup(backup, password: password)
                XCTAssertEqual(first, WalletLeakImportSummary(added: 2, alreadyHere: 0))
                XCTAssertEqual(try other.cards.map(other.contents), cards)

                var edited = cards[0]
                edited.details.cvv = "555"
                try other.save(edited)
                let second = try await other.importBackup(backup, password: password)
                XCTAssertEqual(second, WalletLeakImportSummary(added: 0, alreadyHere: 2))
                XCTAssertEqual(try other.contents(of: other.cards[0]).details.cvv, "555")
            }
        }
    }

    func testBackupNeedsItsPassword() async throws {
        try await withStore { store, _, _ in
            try await store.unlock()
            try store.save(card())
            await assertThrows(.passwordTooShort) { _ = try await store.exportBackup(password: "short") }
            let backup = try await store.exportBackup(password: password)
            await assertThrows(.wrongPassword) {
                _ = try await store.importBackup(backup, password: "wrong horse")
            }
        }
    }

    func testImportRefusesOtherFiles() async throws {
        let cases: [(String, WalletLeakError)] = [
            ("not json", .notABackup),
            (#"{"format":"orchard.ciggy","version":1}"#, .notABackup),
            (#"{"format":"orchard.walletleak","version":1}"#, .notABackup),
            (#"{"format":"orchard.walletleak","version":1,"rounds":2000000000,"salt":"AAAA","sealed":"AAAA"}"#, .notABackup),
            (#"{"format":"orchard.walletleak","version":1,"rounds":600000,"salt":"","sealed":"AAAA"}"#, .notABackup),
            (#"{"format":"orchard.walletleak","version":2,"sealed":[]}"#, .newerBackup),
        ]
        for (text, expected) in cases {
            XCTAssertThrowsError(try WalletLeakBackup.check(Data(text.utf8)), text) {
                XCTAssertEqual($0 as? WalletLeakError, expected, text)
            }
        }
    }

    func testPasswordKeyMatchesAKnownAnswer() throws {
        let key = try WalletLeakBackup.deriveKey(password: "password", salt: Data("salt".utf8), rounds: 4_096)
        let hex = key.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
        XCTAssertEqual(hex, "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }

    // MARK: - Typing

    func testNetworks() {
        let cases: [(String, WalletLeakNetwork)] = [
            ("4111111111111111", .visa),
            ("5555555555554444", .mastercard),
            ("2223003122003222", .mastercard),
            ("378282246310005", .amex),
            ("6011111111111117", .discover),
            ("6521111111111117", .rupay),
            ("6070111111111111", .rupay),
            ("8171111111111111", .rupay),
            ("3530111333300000", .rupay),
            ("3566002020360505", .rupay),
            ("3540111111111111", .jcb),
            ("36227206271667", .diners),
            ("9", .other),
            ("", .other),
        ]
        for (number, network) in cases {
            XCTAssertEqual(WalletLeakNetwork.detect(number), network, number)
        }
    }

    func testNumbers() {
        XCTAssertEqual(WalletLeakNumber.grouped("4111111111111111"), "4111 1111 1111 1111")
        XCTAssertEqual(WalletLeakNumber.grouped("41111"), "4111 1")
        XCTAssertEqual(WalletLeakNumber.grouped("4111"), "4111")
        XCTAssertEqual(WalletLeakNumber.grouped("378282246310005"), "3782 822463 10005")
        XCTAssertEqual(WalletLeakNumber.grouped(""), "")
        XCTAssertEqual(WalletLeakNumber.digits(in: "४१11-11 ab"), "411111")

        XCTAssertTrue(WalletLeakNumber.passesCheck("4111111111111111"))
        XCTAssertTrue(WalletLeakNumber.passesCheck("378282246310005"))
        XCTAssertFalse(WalletLeakNumber.passesCheck("4111111111111112"))
        XCTAssertFalse(WalletLeakNumber.passesCheck("4111111111111171"))
    }

    func testExpiry() {
        XCTAssertEqual(WalletLeakExpiry.format("0"), "0")
        XCTAssertEqual(WalletLeakExpiry.format("08"), "08")
        XCTAssertEqual(WalletLeakExpiry.format("083"), "08/3")
        XCTAssertEqual(WalletLeakExpiry.format("08/31"), "08/31")
        XCTAssertEqual(WalletLeakExpiry.format("08/311"), "08/31")
        XCTAssertEqual(WalletLeakExpiry.format("08/2031"), "08/31")

        XCTAssertTrue(WalletLeakExpiry.isValid("12/29"))
        for bad in ["", "00/29", "13/29", "1/29", "1229", "12/2029"] {
            XCTAssertFalse(WalletLeakExpiry.isValid(bad), bad)
        }
    }
}
