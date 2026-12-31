import UIKit
import UniformTypeIdentifiers

enum WalletLeakClipboard {
    static let lifetime: TimeInterval = 60

    /// Copies for a minute, and only to this iPhone. iOS clears it even if Orchard is closed.
    @MainActor
    static func copy(_ text: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [
                .localOnly: true,
                .expirationDate: Date.now.addingTimeInterval(lifetime),
            ]
        )
    }
}
