import Foundation
import Observation

@MainActor
@Observable
final class CiggySettings {
    static let shared = CiggySettings()

    private static let themeKey = "ciggy.settings.theme"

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
            .flatMap(AppTheme.init(rawValue:)) ?? .coral
    }
}
