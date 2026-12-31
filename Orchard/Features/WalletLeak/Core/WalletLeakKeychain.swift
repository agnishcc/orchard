import Foundation
import LocalAuthentication
import Security

/// Holds the one key that opens every card.
protocol WalletLeakKeyVault: Sendable {
    /// Asks for Face ID, then returns the key. A new one is made only if none is
    /// saved and `createIfMissing` is true. An existing key is never replaced.
    func key(reason: String, createIfMissing: Bool) async throws -> Data
}

/// Keeps the key in the Keychain, on this iPhone only. iOS itself refuses to read
/// it without Face ID, and there is no passcode fallback.
struct WalletLeakKeychain: WalletLeakKeyVault {
    private static let keyLength = 32

    private var itemQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.orchard.ios",
            kSecAttrAccount as String: "walletleak.key",
        ]
    }

    func key(reason: String, createIfMissing: Bool) async throws -> Data {
        let context = LAContext()
        // An empty title removes the button that offers another way in.
        context.localizedFallbackTitle = ""
        var problem: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &problem) else {
            throw Self.error(for: problem)
        }
        do {
            guard try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: reason
            ) else {
                throw WalletLeakError.faceIDFailed
            }
        } catch {
            throw Self.error(for: error)
        }

        // The context has just passed Face ID, so this read doesn't ask again.
        var query = itemQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext as String] = context
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, data.count == Self.keyLength else {
                throw WalletLeakError.keyMissing
            }
            return data
        case errSecItemNotFound:
            guard createIfMissing else { throw WalletLeakError.keyMissing }
            return try makeKey()
        case errSecUserCanceled:
            throw WalletLeakError.cancelled
        default:
            throw WalletLeakError.keychain(status)
        }
    }

    private func makeKey() throws -> Data {
        var bytes = [UInt8](repeating: 0, count: Self.keyLength)
        let randomStatus = SecRandomCopyBytes(kSecRandomDefault, Self.keyLength, &bytes)
        guard randomStatus == errSecSuccess else { throw WalletLeakError.keychain(randomStatus) }

        // `biometryAny` still opens after Face ID is set up again.
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .biometryAny,
            nil
        ) else {
            throw WalletLeakError.keychain(errSecParam)
        }
        let key = Data(bytes)
        var item = itemQuery
        item[kSecValueData as String] = key
        item[kSecAttrAccessControl as String] = access
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw WalletLeakError.keychain(status) }
        return key
    }

    private static func error(for error: (any Error)?) -> WalletLeakError {
        switch (error as? LAError)?.code {
        case .userCancel, .appCancel, .systemCancel, .userFallback: .cancelled
        case .biometryLockout: .faceIDLockedOut
        case .biometryNotEnrolled, .passcodeNotSet: .faceIDNotSetUp
        case .biometryNotAvailable: .faceIDUnavailable
        default: .faceIDFailed
        }
    }
}
