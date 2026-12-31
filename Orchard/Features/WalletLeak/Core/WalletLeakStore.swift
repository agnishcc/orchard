import CryptoKit
import Foundation
import Observation

/// The saved cards, and whether their details can be read right now.
@MainActor
@Observable
final class WalletLeakStore {
    static let shared = WalletLeakStore(
        directory: AppGroup.directory(named: "WalletLeak"),
        vault: WalletLeakKeychain()
    )

    /// How long the cards stay unlocked after Wallet Leak leaves the screen, so a
    /// number can be pasted elsewhere before coming back for the CVV.
    static let relockDelay: Duration = .seconds(60)

    /// Nil until the file has been read. Nothing is written before then.
    private var document: WalletLeakDocument?
    private(set) var storageError: JSONFileError?
    /// Cards are saved, but the key that opens them is gone.
    private(set) var isKeyMissing = false
    /// Present only while unlocked.
    private var key: SymmetricKey?

    /// True while Face ID is on screen, which also makes the app inactive.
    @ObservationIgnored
    private(set) var isAuthenticating = false
    @ObservationIgnored
    private var isShowing = false
    @ObservationIgnored
    private var leftAt: ContinuousClock.Instant?
    @ObservationIgnored
    private var relockTask: Task<Void, Never>?

    @ObservationIgnored
    private let file: JSONFileStore<WalletLeakDocument>
    @ObservationIgnored
    private let vault: any WalletLeakKeyVault

    init(directory: URL, vault: any WalletLeakKeyVault) {
        self.vault = vault
        file = JSONFileStore(
            fileURL: directory.appendingPathComponent("cards.json"),
            isLockedWithPhone: true
        )
        reload()
    }

    /// In display order.
    var cards: [WalletLeakCard] {
        document?.cards ?? []
    }

    var isUnlocked: Bool {
        key != nil
    }

    // MARK: - Storage

    /// Reads the file if it hasn't been read yet.
    func reload() {
        _ = try? loadedDocument()
    }

    @discardableResult
    private func loadedDocument() throws -> WalletLeakDocument {
        if let document { return document }
        do {
            let loaded = try file.load() ?? WalletLeakDocument()
            document = loaded
            storageError = nil
            return loaded
        } catch {
            storageError = (error as? JSONFileError) ?? .unreadable
            throw error
        }
    }

    /// Starts over with no cards. The file that can't be used is kept beside the new one.
    func startFresh() throws {
        guard storageError == .corrupt || isKeyMissing else { return }
        try file.setAside()
        lock()
        document = nil
        isKeyMissing = false
        reload()
    }

    /// Applies a change only if it can be saved.
    @discardableResult
    private func mutate<T>(_ change: (inout [WalletLeakCard]) throws -> T) throws -> T {
        var updated = try loadedDocument()
        let result = try change(&updated.cards)
        try excludeFromDeviceBackup()
        try file.save(updated)
        document = updated
        return result
    }

    /// Bank names and last digits are readable in the file, so it stays out of iCloud.
    /// The folder is marked because each save replaces the file.
    private func excludeFromDeviceBackup() throws {
        do {
            var folder = file.fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        } catch {
            throw JSONFileError.writeFailed(error.localizedDescription)
        }
    }

    // MARK: - Locking

    /// Asks for Face ID unless already unlocked. `askAgain` always asks.
    func unlock(askAgain: Bool = false) async throws {
        if isUnlocked, !askAgain { return }
        guard !isAuthenticating else { throw WalletLeakError.cancelled }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let saved = try loadedDocument().cards
        do {
            let data = try await vault.key(
                reason: String(localized: "Show your card details."),
                createIfMissing: saved.isEmpty
            )
            let candidate = SymmetricKey(data: data)
            // A key that opens nothing isn't the one these cards were locked with.
            guard saved.isEmpty || saved.contains(where: { card in
                (try? WalletLeakCipher.open(card, with: candidate)) != nil
            }) else {
                throw WalletLeakError.keyMissing
            }
            key = candidate
            isKeyMissing = false
        } catch WalletLeakError.keyMissing {
            isKeyMissing = true
            throw WalletLeakError.keyMissing
        }
        if !isShowing { startRelockCountdown(at: .now) }
    }

    func lock() {
        key = nil
        leftAt = nil
        relockTask?.cancel()
        relockTask = nil
    }

    /// Call when Wallet Leak comes on or goes off the screen.
    func setShowing(_ showing: Bool, at now: ContinuousClock.Instant = .now) {
        isShowing = showing
        if showing {
            lockIfOverdue(at: now)
            leftAt = nil
            relockTask?.cancel()
            relockTask = nil
        } else if isUnlocked {
            startRelockCountdown(at: now)
        }
    }

    /// The countdown can't run while iOS has the app suspended, so check on return.
    func lockIfOverdue(at now: ContinuousClock.Instant = .now) {
        guard let leftAt, leftAt.duration(to: now) >= Self.relockDelay else { return }
        lock()
    }

    private func startRelockCountdown(at now: ContinuousClock.Instant) {
        leftAt = now
        relockTask?.cancel()
        relockTask = Task { [weak self] in
            try? await Task.sleep(for: Self.relockDelay)
            guard !Task.isCancelled else { return }
            self?.lock()
        }
    }

    // MARK: - Cards

    /// Everything about a card. Works only while unlocked.
    func contents(of card: WalletLeakCard) throws -> WalletLeakContents {
        guard let key else { throw WalletLeakError.locked }
        do {
            return try WalletLeakCipher.open(card, with: key)
        } catch {
            throw WalletLeakError.cardDamaged("\(card.bank) •• \(card.lastFour)")
        }
    }

    /// Adds a card in front, or replaces the one with the same ID.
    func save(_ contents: WalletLeakContents) throws {
        guard let key else { throw WalletLeakError.locked }
        try contents.validate()
        let card = try WalletLeakCipher.seal(contents, with: key)
        try mutate { cards in
            if let index = cards.firstIndex(where: { $0.id == card.id }) {
                cards[index] = card
            } else {
                cards.append(card)
            }
        }
    }

    func delete(id: UUID) throws {
        guard isUnlocked else { throw WalletLeakError.locked }
        try mutate { cards in
            guard cards.contains(where: { $0.id == id }) else { throw WalletLeakError.cardNotFound }
            cards.removeAll { $0.id == id }
        }
    }

    /// Puts the cards in the order of `ids`.
    func reorder(_ ids: [UUID]) throws {
        try mutate { cards in
            let position = Dictionary(ids.enumerated().map { ($0.element, $0.offset) }) { first, _ in first }
            cards.sort { position[$0.id, default: .max] < position[$1.id, default: .max] }
        }
    }

    // MARK: - Backup

    /// Always asks for Face ID, because the result holds every card.
    func exportBackup(password: String) async throws -> Data {
        try await unlock(askAgain: true)
        return try await WalletLeakBackup.encode(cards.map(contents), password: password)
    }

    /// Adds the cards that aren't here yet. Nothing already here changes.
    func importBackup(_ data: Data, password: String) async throws -> WalletLeakImportSummary {
        let backup = try await WalletLeakBackup.decode(data, password: password)
        try await unlock()
        guard let key else { throw WalletLeakError.locked }
        return try mutate { cards in
            var known = Set(cards.map(\.id))
            let new = backup.filter { known.insert($0.id).inserted }
            cards += try new.map { try WalletLeakCipher.seal($0, with: key) }
            return WalletLeakImportSummary(added: new.count, alreadyHere: backup.count - new.count)
        }
    }
}
