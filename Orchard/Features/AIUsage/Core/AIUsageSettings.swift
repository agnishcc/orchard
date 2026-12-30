import Foundation
import Observation

enum AIUsageIconStyle: String, CaseIterable, Identifiable, Sendable {
    case color
    case monochrome

    var id: String { rawValue }

    var title: String {
        switch self {
        case .color: String(localized: "Full Color")
        case .monochrome: String(localized: "Monochrome")
        }
    }
}

@MainActor
@Observable
final class AIUsageSettings {
    static let shared = AIUsageSettings()

    private enum Key {
        static let theme = "aiusage.settings.theme"
        static let showsRemaining = "aiusage.settings.showsRemaining"
        static let iconStyle = "aiusage.settings.iconStyle"
        static let serverAddress = "aiusage.settings.serverAddress"
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    @ObservationIgnored
    private let tokenStore: any AIUsageTokenStoring

    var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: Key.theme) }
    }

    /// Shows how much of each limit is left instead of used.
    var showsRemaining: Bool {
        didSet { defaults.set(showsRemaining, forKey: Key.showsRemaining) }
    }

    /// Whether provider icons render in full color or monochrome.
    var iconStyle: AIUsageIconStyle {
        didSet { defaults.set(iconStyle.rawValue, forKey: Key.iconStyle) }
    }

    private(set) var serverAddress: String
    private(set) var apiToken: String

    var connection: AIUsageConnection? {
        guard !apiToken.isEmpty, let url = EmilyAddress.parse(serverAddress) else { return nil }
        return AIUsageConnection(baseURL: url, apiToken: apiToken)
    }

    init(
        defaults: UserDefaults = AppGroup.defaults,
        tokenStore: any AIUsageTokenStoring = AIUsageKeychain()
    ) {
        self.defaults = defaults
        self.tokenStore = tokenStore
        self.theme = defaults.string(forKey: Key.theme)
            .flatMap(AppTheme.init(rawValue:)) ?? .purple
        self.showsRemaining = defaults.bool(forKey: Key.showsRemaining)
        self.iconStyle = defaults.string(forKey: Key.iconStyle)
            .flatMap(AIUsageIconStyle.init(rawValue:)) ?? .color
        self.serverAddress = defaults.string(forKey: Key.serverAddress) ?? ""
        self.apiToken = tokenStore.readToken()
    }

    /// The connection, re-reading the token if Keychain was locked at launch.
    func resolveConnection() -> AIUsageConnection? {
        if apiToken.isEmpty && !serverAddress.isEmpty {
            apiToken = tokenStore.readToken()
        }
        return connection
    }

    /// Saves a connection, or removes it when nil. Returns false, changing nothing,
    /// if the token can't be stored.
    func setConnection(_ connection: AIUsageConnection?) -> Bool {
        guard tokenStore.writeToken(connection?.apiToken ?? "") else { return false }
        serverAddress = connection?.baseURL.absoluteString ?? ""
        apiToken = connection?.apiToken ?? ""
        defaults.set(serverAddress, forKey: Key.serverAddress)
        return true
    }
}
