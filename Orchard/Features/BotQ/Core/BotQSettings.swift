import Foundation
import Observation

@MainActor
protocol BotQTokenStoring {
    func readToken() -> String
    func writeToken(_ token: String) -> Bool
}

@MainActor
struct BotQKeychainTokenStore: BotQTokenStoring {
    func readToken() -> String {
        BotQKeychain.readAPIToken()
    }

    func writeToken(_ token: String) -> Bool {
        BotQKeychain.writeAPIToken(token)
    }
}

@MainActor
@Observable
final class BotQSettings {
    static let shared = BotQSettings()
    static let fallbackSender = "orchard"

    private enum Key {
        static let theme = "botq.settings.theme"
        static let serverAddress = "botq.settings.serverAddress"
        static let defaultSender = "botq.settings.defaultSender"
        static let autoSyncChannels = "botq.settings.autoSyncChannels"
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    @ObservationIgnored
    private let tokenStore: any BotQTokenStoring

    var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: Key.theme)
        }
    }

    var serverAddress: String {
        didSet {
            defaults.set(serverAddress, forKey: Key.serverAddress)
        }
    }

    var defaultSender: String {
        didSet {
            let normalized = BotQValidation.normalizeIdentifier(defaultSender)
            if normalized != defaultSender {
                defaultSender = normalized
                return
            }
            defaults.set(normalized, forKey: Key.defaultSender)
        }
    }

    var autoSyncChannels: Bool {
        didSet {
            defaults.set(autoSyncChannels, forKey: Key.autoSyncChannels)
        }
    }

    private(set) var apiToken: String

    var connection: BotQConnection? {
        guard let url = BotQAddress.parse(serverAddress) else { return nil }
        let trimmed = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return BotQConnection(baseURL: url, apiToken: trimmed)
    }

    /// The connection, re-reading the token if it was unavailable at launch. A
    /// Shortcut can start the app before the first unlock, when Keychain is locked.
    func resolveConnection() -> BotQConnection? {
        if apiToken.isEmpty && !serverAddress.isEmpty {
            apiToken = tokenStore.readToken()
        }
        return connection
    }

    var effectiveSender: String {
        BotQValidation.isValidName(defaultSender) ? defaultSender : Self.fallbackSender
    }

    init(
        defaults: UserDefaults = AppGroup.defaults,
        tokenStore: any BotQTokenStoring = BotQKeychainTokenStore()
    ) {
        self.defaults = defaults
        self.tokenStore = tokenStore
        self.theme = defaults.string(forKey: Key.theme)
            .flatMap(AppTheme.init(rawValue:)) ?? .amber
        self.serverAddress = defaults.string(forKey: Key.serverAddress) ?? ""
        let storedSender = defaults.string(forKey: Key.defaultSender) ?? Self.fallbackSender
        self.defaultSender = BotQValidation.normalizeIdentifier(storedSender)
        self.autoSyncChannels = defaults.bool(forKey: Key.autoSyncChannels)
        self.apiToken = tokenStore.readToken()
    }

    @discardableResult
    func saveConnection(address: String, token: String) -> Bool {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedAddress.isEmpty || trimmedToken.isEmpty {
            guard tokenStore.writeToken("") else { return false }
            serverAddress = ""
            apiToken = ""
            return true
        }
        guard let url = BotQAddress.parse(trimmedAddress) else { return false }
        guard tokenStore.writeToken(trimmedToken) else { return false }
        serverAddress = url.absoluteString
        apiToken = trimmedToken
        return true
    }

    @discardableResult
    func disconnect() -> Bool {
        saveConnection(address: "", token: "")
    }
}
