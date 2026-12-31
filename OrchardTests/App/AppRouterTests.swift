import UIKit
import XCTest
@testable import Orchard

@MainActor
final class AppRouterTests: XCTestCase {
    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let suiteName = "com.orchard.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        body(defaults)
    }

    func testEveryAppHasUniqueTabsEndingInSettings() {
        for app in MiniApp.allCases {
            XCTAssertFalse(app.contentTabs.isEmpty)
            XCTAssertEqual(app.tabs.last, .settings)
            XCTAssertLessThanOrEqual(app.tabs.count, 5, "iPhone collapses a sixth tab into More")
        }
        let contentTabs = MiniApp.allCases.flatMap(\.contentTabs)
        XCTAssertEqual(Set(contentTabs).count, contentTabs.count)
    }

    func testEveryTabHasASymbol() {
        for tab in MiniApp.allCases.flatMap(\.tabs) {
            XCTAssertNotNil(UIImage(systemName: tab.systemImage), "No symbol called \(tab.systemImage)")
        }
    }

    func testFirstLaunchOpensWatteryToday() {
        withDefaults { defaults in
            let router = AppRouter(defaults: defaults)
            XCTAssertEqual(router.selectedApp, .wattery)
            XCTAssertEqual(router.selectedTab, .watteryToday)
        }
    }

    func testEachAppReturnsToItsLastTab() {
        withDefaults { defaults in
            let router = AppRouter(defaults: defaults)
            router.select(.watteryStats)
            router.open(.botq)
            XCTAssertEqual(router.selectedTab, .botqInbox)
            router.select(.botqChannels)
            router.open(.wattery)
            XCTAssertEqual(router.selectedTab, .watteryStats)
            router.open(.botq)
            XCTAssertEqual(router.selectedTab, .botqChannels)
        }
    }

    func testSwitchingFromSettingsLandsOnAppContent() {
        withDefaults { defaults in
            let router = AppRouter(defaults: defaults)
            router.select(.watteryHistory)
            router.select(.settings)
            XCTAssertEqual(router.selectedTab, .settings)
            router.open(.botq)
            XCTAssertEqual(router.selectedTab, .botqInbox)
            router.open(.wattery)
            XCTAssertEqual(router.selectedTab, .watteryHistory)
        }
    }

    func testIgnoresTabsOfOtherApps() {
        withDefaults { defaults in
            let router = AppRouter(defaults: defaults)
            router.open(.botq)
            router.select(.watteryStats)
            XCTAssertEqual(router.selectedTab, .botqInbox)
        }
    }

    func testRestoresAppAndTabAfterRelaunch() {
        withDefaults { defaults in
            let router = AppRouter(defaults: defaults)
            router.open(.botq, tab: .botqChannels)
            let relaunched = AppRouter(defaults: defaults)
            XCTAssertEqual(relaunched.selectedApp, .botq)
            XCTAssertEqual(relaunched.selectedTab, .botqChannels)
        }
    }

    func testAppearancePersists() {
        withDefaults { defaults in
            let settings = AppSettings(defaults: defaults)
            XCTAssertEqual(settings.appearance, .system)
            settings.appearance = .dark
            XCTAssertEqual(AppSettings(defaults: defaults).appearance, .dark)
        }
    }
}
