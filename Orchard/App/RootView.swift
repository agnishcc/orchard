import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var appSettings
    @Environment(WatterySettings.self) private var watterySettings
    @Environment(BotQSettings.self) private var botqSettings
    @Environment(BotQChannelStore.self) private var botqChannels
    @Environment(EmilySettings.self) private var emilySettings
    @Environment(CiggySettings.self) private var ciggySettings
    @Environment(AIUsageSettings.self) private var aiUsageSettings
    @Environment(WalletLeakSettings.self) private var walletLeakSettings

    /// Each app keeps its own accent, so the colour shows which app is open.
    private var theme: AppTheme {
        switch router.selectedApp {
        case .wattery: watterySettings.theme
        case .botq: botqSettings.theme
        case .emily: emilySettings.theme
        case .ciggy: ciggySettings.theme
        case .aiUsage: aiUsageSettings.theme
        case .walletLeak: walletLeakSettings.theme
        }
    }

    private var needsWatteryOnboarding: Bool {
        router.selectedApp == .wattery && !watterySettings.onboardingCompleted
    }

    var body: some View {
        Group {
            if needsWatteryOnboarding {
                OnboardingView()
            } else {
                tabView
            }
        }
        .preferredColorScheme(appSettings.appearance.colorScheme)
        .appAccent(theme)
        .onAppear {
            syncWindowAppearance()
        }
        .onChange(of: appSettings.appearance) { _, _ in
            syncWindowAppearance()
        }
        .onChange(of: theme) { _, _ in
            syncWindowAppearance()
        }
        // These run whichever app is showing, so background work never pauses.
        .watteryLifecycle()
        .botqLifecycle()
        .emilyLifecycle()
        .ciggyLifecycle()
        .aiUsageLifecycle()
        .walletLeakLifecycle()
    }

    private var tabView: some View {
        TabView(
            selection: Binding(
                get: { router.selectedTab },
                set: { router.select($0) }
            )
        ) {
            ForEach(router.selectedApp.tabs) { tab in
                AppTabContent(tab: tab)
                    .tabItem {
                        Label(tab.title, systemImage: tab.systemImage)
                    }
                    .badge(tab == .botqChannels ? botqChannels.waitingCount : 0)
                    .tag(tab)
            }
        }
        .applyLiquidGlassTabBar()
        // A new identity per app gives each one a fresh tab bar.
        .id(router.selectedApp)
    }

    private func syncWindowAppearance() {
        let style: UIUserInterfaceStyle = switch appSettings.appearance {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
                window.tintColor = theme.uiColor
            }
        }
    }
}

private struct AppTabContent: View {
    @Environment(HydrationService.self) private var hydrationService
    @Environment(WatterySettings.self) private var watterySettings

    let tab: AppTab

    var body: some View {
        switch tab {
        case .watteryToday:
            TodayView(hydrationService: hydrationService, settings: watterySettings)
        case .watteryHistory:
            HistoryView()
        case .watteryStats:
            WatteryStatsView()
        case .botqInbox:
            BotQInboxView()
        case .botqChannels:
            BotQChannelsView()
        case .emilyEMIs:
            EmilyEMIsView()
        case .emilyAccounts:
            EmilyAccountsView()
        case .emilyStats:
            EmilyStatsView()
        case .ciggyHome:
            CiggyHomeView()
        case .ciggyActivity:
            CiggyActivityView()
        case .aiUsageNow:
            AIUsageNowView()
        case .aiUsageHistory:
            AIUsageHistoryView()
        case .aiUsageCost:
            AIUsageCostView()
        case .aiUsageTokens:
            AIUsageTokensView()
        case .walletLeakCards:
            WalletLeakCardsView()
        case .settings:
            SettingsView()
        }
    }
}
