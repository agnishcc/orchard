import CommonCrypto
import CryptoKit
import Foundation

/// The exported file: every card, encrypted with a key made from the user's password.
enum WalletLeakBackup {
    static let format = "orchard.walletleak"
    static let currentVersion = 1
    static let minimumPasswordLength = 8

    /// Slows down guessing the password of a stolen file.
    private static let rounds = 600_000
    /// A file asking for more than this would hang the app.
    private static let allowedRounds = 100_000...5_000_000
    private static let keyLength = 32

    private struct Header: Decodable {
        let format: String
        let version: Int
    }

    private struct File: Codable {
        let format: String
        let version: Int
        let rounds: Int
        let salt: Data
        let sealed: Data
    }

    // Both are slow on purpose. They are async and belong to no actor, so they
    // run off the main thread.

    static func encode(_ cards: [WalletLeakContents], password: String) async throws -> Data {
        guard password.count >= minimumPasswordLength else { throw WalletLeakError.passwordTooShort }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let key = try deriveKey(password: password, salt: salt, rounds: rounds)
        guard let sealed = try AES.GCM.seal(JSONEncoder().encode(cards), using: key).combined else {
            throw WalletLeakError.encryptionFailed
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(
            File(format: format, version: currentVersion, rounds: rounds, salt: salt, sealed: sealed)
        )
    }

    static func decode(_ data: Data, password: String) async throws -> [WalletLeakContents] {
        let file = try readFile(data)
        let key = try deriveKey(password: password, salt: file.salt, rounds: file.rounds)
        guard let box = try? AES.GCM.SealedBox(combined: file.sealed),
              let opened = try? AES.GCM.open(box, using: key) else {
            throw WalletLeakError.wrongPassword
        }
        guard let cards = try? JSONDecoder().decode([WalletLeakContents].self, from: opened) else {
            throw WalletLeakError.notABackup
        }
        do {
            try cards.forEach { try $0.validate() }
        } catch {
            throw WalletLeakError.notABackup
        }
        return cards
    }

    /// Checks that `data` is a backup this version can read, before asking for its password.
    static func check(_ data: Data) throws {
        _ = try readFile(data)
    }

    private static func readFile(_ data: Data) throws -> File {
        let decoder = JSONDecoder()
        // The header goes first: a newer version may hold what this one can't read.
        guard let header = try? decoder.decode(Header.self, from: data), header.format == format else {
            throw WalletLeakError.notABackup
        }
        guard header.version <= currentVersion else { throw WalletLeakError.newerBackup }
        guard let file = try? decoder.decode(File.self, from: data),
              allowedRounds.contains(file.rounds), !file.salt.isEmpty else {
            throw WalletLeakError.notABackup
        }
        return file
    }

    /// PBKDF2 with HMAC-SHA256.
    static func deriveKey(password: String, salt: Data, rounds: Int) throws -> SymmetricKey {
        // The same password can be typed as different bytes, such as é as one character or two.
        let passwordBytes = password.precomposedStringWithCanonicalMapping.utf8.map { CChar(bitPattern: $0) }
        let saltBytes = [UInt8](salt)
        var derived = [UInt8](repeating: 0, count: keyLength)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2),
            passwordBytes,
            passwordBytes.count,
            saltBytes,
            saltBytes.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
            UInt32(rounds),
            &derived,
            keyLength
        )
        guard status == Int32(kCCSuccess) else { throw WalletLeakError.encryptionFailed }
        return SymmetricKey(data: derived)
    }
}

struct WalletLeakImportSummary: Equatable, Sendable {
    let added: Int
    let alreadyHere: Int

    var text: String {
        let addedText = added == 1
            ? String(localized: "Added 1 card.")
            : String(localized: "Added \(added) cards.")
        guard alreadyHere > 0 else { return addedText }
        return addedText + " " + String(localized: "\(alreadyHere) already here, left unchanged.")
    }
}
