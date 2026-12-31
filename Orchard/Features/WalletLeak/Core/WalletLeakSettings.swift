import Foundation
import Observation

@MainActor
@Observable
final class WalletLeakSettings {
    static let shared = WalletLeakSettings()

    private static let themeKey = "walletleak.settings.theme"

    @ObservationIgnored
    private let defaults: UserDefaults

    var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: Self.themeKey)
        }
    }

    init(defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
        self.theme = defaults.string(forKey: Self.themeKey)
            .flatMap(AppTheme.init(rawValue:)) ?? .indigo
    }
}
