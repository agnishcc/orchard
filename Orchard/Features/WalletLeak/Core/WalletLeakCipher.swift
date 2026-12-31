import CryptoKit
import Foundation

/// Encrypts each card's details with AES-GCM. The card's ID is part of the check,
/// so details moved from one card to another don't open.
enum WalletLeakCipher {
    static func seal(_ contents: WalletLeakContents, with key: SymmetricKey) throws -> WalletLeakCard {
        let box = try AES.GCM.seal(
            JSONEncoder().encode(contents.details),
            using: key,
            authenticating: tag(contents.id)
        )
        guard let sealed = box.combined else { throw WalletLeakError.encryptionFailed }
        return WalletLeakCard(
            id: contents.id,
            bank: contents.bank,
            nickname: contents.nickname,
            network: contents.network,
            style: contents.style,
            bankID: contents.bankID,
            designID: contents.designID,
            lastFour: String(contents.details.number.suffix(4)),
            sealed: sealed
        )
    }

    static func open(_ card: WalletLeakCard, with key: SymmetricKey) throws -> WalletLeakContents {
        let data = try AES.GCM.open(
            AES.GCM.SealedBox(combined: card.sealed),
            using: key,
            authenticating: tag(card.id)
        )
        return WalletLeakContents(
            id: card.id,
            bank: card.bank,
            nickname: card.nickname,
            network: card.network,
            style: card.style,
            bankID: card.bankID,
            designID: card.designID,
            details: try JSONDecoder().decode(WalletLeakDetails.self, from: data)
        )
    }

    private static func tag(_ id: UUID) -> Data {
        Data(id.uuidString.utf8)
    }
}
