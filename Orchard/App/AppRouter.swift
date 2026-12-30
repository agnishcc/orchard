import Foundation
import Observation

/// Owns which mini app is showing and which of its tabs is selected.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    private enum Key {
        static let selectedApp = "app.selectedApp"
        static func lastTab(_ app: MiniApp) -> String { "app.lastTab.\(app.rawValue)" }
    }

    private(set) var selectedApp: MiniApp
    private(set) var selectedTab: AppTab

    @ObservationIgnored
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
        let app = defaults.string(forKey: Key.selectedApp).flatMap(MiniApp.init(rawValue:)) ?? .wattery
        self.selectedApp = app
        self.selectedTab = Self.lastTab(for: app, in: defaults)
    }

    /// Shows `app` on `tab`, or on the tab it was last left on.
    func open(_ app: MiniApp, tab: AppTab? = nil) {
        selectedApp = app
        defaults.set(app.rawValue, forKey: Key.selectedApp)
        select(tab ?? Self.lastTab(for: app, in: defaults))
    }

    /// Selects a tab of the current app. Tabs of other apps are ignored, because
    /// a tab bar being torn down can still report its old selection.
    func select(_ tab: AppTab) {
        guard selectedApp.tabs.contains(tab) else { return }
        selectedTab = tab
        // Settings is shared, so it is not remembered: switching apps from
        // Settings should land on the chosen app's own screen.
        if tab != .settings {
            defaults.set(tab.rawValue, forKey: Key.lastTab(selectedApp))
        }
    }

    private static func lastTab(for app: MiniApp, in defaults: UserDefaults) -> AppTab {
        guard let stored = defaults.string(forKey: Key.lastTab(app)).flatMap(AppTab.init(rawValue:)),
              app.contentTabs.contains(stored) else {
            return app.contentTabs[0]
        }
        return stored
    }
}
