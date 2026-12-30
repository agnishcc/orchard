import Foundation

/// A feature app hosted inside Orchard. Adding one means adding a case here,
/// its tabs in `AppTab`, their screens in `AppTabContent`, its accent in
/// `RootView`, and its settings page in `SettingsView`.
enum MiniApp: String, CaseIterable, Identifiable, Sendable {
    case wattery
    case botq
    case emily

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wattery: "Wattery"
        case .botq: "BotQ"
        case .emily: "Emily"
        }
    }

    var systemImage: String {
        switch self {
        case .wattery: "drop.fill"
        case .botq: "tray.2.fill"
        case .emily: "indianrupeesign.circle.fill"
        }
    }

    /// The app's own tabs, in display order. Settings is appended by `tabs`.
    var contentTabs: [AppTab] {
        switch self {
        case .wattery: [.watteryToday, .watteryHistory, .watteryStats]
        case .botq: [.botqInbox, .botqChannels]
        case .emily: [.emilyEMIs, .emilyAccounts, .emilyStats]
        }
    }

    var tabs: [AppTab] {
        contentTabs + [.settings]
    }
}

enum AppTab: String, Hashable, Identifiable, Sendable {
    case watteryToday
    case watteryHistory
    case watteryStats
    case botqInbox
    case botqChannels
    case emilyEMIs
    case emilyAccounts
    case emilyStats
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .watteryToday: String(localized: "Today")
        case .watteryHistory: String(localized: "History")
        case .watteryStats: String(localized: "Stats")
        case .botqInbox: String(localized: "Inbox")
        case .botqChannels: String(localized: "Channels")
        case .emilyEMIs: String(localized: "EMIs")
        case .emilyAccounts: String(localized: "Accounts")
        case .emilyStats: String(localized: "Stats")
        case .settings: String(localized: "Settings")
        }
    }

    var systemImage: String {
        switch self {
        case .watteryToday: "drop.fill"
        case .watteryHistory: "calendar"
        case .watteryStats: "chart.bar"
        case .botqInbox: "tray.2.fill"
        case .botqChannels: "number"
        case .emilyEMIs: "indianrupeesign.circle.fill"
        case .emilyAccounts: "creditcard"
        case .emilyStats: "chart.bar"
        case .settings: "gearshape"
        }
    }
}
