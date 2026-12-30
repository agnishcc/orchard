import Foundation
import Observation

@MainActor
protocol EmilyTokenStoring {
    func readToken() -> String
    func writeToken(_ token: String) -> Bool
}

@MainActor
struct EmilyKeychainTokenStore: EmilyTokenStoring {
    func readToken() -> String {
        EmilyKeychain.readAPIToken()
    }

    func writeToken(_ token: String) -> Bool {
        EmilyKeychain.writeAPIToken(token)
    }
}

@MainActor
@Observable
final class EmilySettings {
    static let shared = EmilySettings()

    private enum Key {
        static let theme = "emily.settings.theme"
        static let serverAddress = "emily.settings.serverAddress"
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    @ObservationIgnored
    private let tokenStore: any EmilyTokenStoring

    var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: Key.theme)
        }
    }

    private(set) var serverAddress: String
    private(set) var apiToken: String

    var connection: EmilyConnection? {
        guard !apiToken.isEmpty, let url = EmilyAddress.parse(serverAddress) else { return nil }
        return EmilyConnection(baseURL: url, apiToken: apiToken)
    }

    init(
        defaults: UserDefaults = AppGroup.defaults,
        tokenStore: any EmilyTokenStoring = EmilyKeychainTokenStore()
    ) {
        self.defaults = defaults
        self.tokenStore = tokenStore
        self.theme = defaults.string(forKey: Key.theme)
            .flatMap(AppTheme.init(rawValue:)) ?? .mint
        self.serverAddress = defaults.string(forKey: Key.serverAddress) ?? ""
        self.apiToken = tokenStore.readToken()
    }

    /// The connection, re-reading the token if Keychain was locked at launch.
    func resolveConnection() -> EmilyConnection? {
        if apiToken.isEmpty && !serverAddress.isEmpty {
            apiToken = tokenStore.readToken()
        }
        return connection
    }

    /// Returns false, changing nothing, if the token can't be stored.
    func saveConnection(_ connection: EmilyConnection) -> Bool {
        guard tokenStore.writeToken(connection.apiToken) else { return false }
        setServerAddress(connection.baseURL.absoluteString)
        apiToken = connection.apiToken
        return true
    }

    func disconnect() -> Bool {
        guard tokenStore.writeToken("") else { return false }
        setServerAddress("")
        apiToken = ""
        return true
    }

    private func setServerAddress(_ address: String) {
        serverAddress = address
        defaults.set(address, forKey: Key.serverAddress)
    }
}
