import Foundation

/// A feature app hosted inside Orchard. Adding one means adding a case here,
/// its tabs in `AppTab`, their screens in `AppTabContent`, its accent in
/// `RootView`, and its settings page in `SettingsView`.
enum MiniApp: String, CaseIterable, Identifiable, Sendable {
    case wattery
    case botq
    case emily
    case ciggy
    case aiUsage
    case walletLeak

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wattery: "Wattery"
        case .botq: "BotQ"
        case .emily: "Emily"
        case .ciggy: "Ciggy"
        case .aiUsage: "AI Usage"
        case .walletLeak: "Wallet Leak"
        }
    }

    var systemImage: String {
        switch self {
        case .wattery: "drop.fill"
        case .botq: "tray.2.fill"
        case .emily: "indianrupeesign.circle.fill"
        case .ciggy: "flame.fill"
        case .aiUsage: "gauge.with.dots.needle.67percent"
        case .walletLeak: "wallet.pass.fill"
        }
    }

    /// The app's own tabs, in display order. Settings is appended by `tabs`.
    var contentTabs: [AppTab] {
        switch self {
        case .wattery: [.watteryToday, .watteryHistory, .watteryStats]
        case .botq: [.botqInbox, .botqChannels]
        case .emily: [.emilyEMIs, .emilyAccounts, .emilyStats]
        case .ciggy: [.ciggyHome, .ciggyActivity]
        case .aiUsage: [.aiUsageNow, .aiUsageHistory, .aiUsageCost, .aiUsageTokens]
        case .walletLeak: [.walletLeakCards]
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
    case ciggyHome
    case ciggyActivity
    case aiUsageNow
    case aiUsageHistory
    case aiUsageCost
    case aiUsageTokens
    case walletLeakCards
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
        case .ciggyHome: String(localized: "Home")
        case .ciggyActivity: String(localized: "Activity")
        case .aiUsageNow: String(localized: "Usage")
        case .aiUsageHistory: String(localized: "History")
        case .aiUsageCost: String(localized: "Cost")
        case .aiUsageTokens: String(localized: "Tokens")
        case .walletLeakCards: String(localized: "Cards")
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
        case .ciggyHome: "flame.fill"
        case .ciggyActivity: "list.bullet"
        case .aiUsageNow: "gauge.with.dots.needle.67percent"
        case .aiUsageHistory: "chart.xyaxis.line"
        case .aiUsageCost: "dollarsign.circle"
        case .aiUsageTokens: "circle.hexagongrid"
        case .walletLeakCards: "creditcard.fill"
        case .settings: "gearshape"
        }
    }
}
