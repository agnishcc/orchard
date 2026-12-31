import SwiftUI
import UIKit

private struct WalletLeakLifecycleModifier: ViewModifier {
    @Environment(WalletLeakStore.self) private var store
    @Environment(WalletLeakDesignStore.self) private var designs
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    @State private var cover = WalletLeakPrivacyCover()

    private var isShowing: Bool {
        scenePhase == .active && router.selectedApp == .walletLeak
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isShowing, initial: true) { _, isShowing in
                store.setShowing(isShowing)
                // Its own task, so leaving Wallet Leak doesn't cut a download short.
                if isShowing { Task { await designs.refreshIfDue() } }
            }
            .onChange(of: scenePhase) { oldPhase, newPhase in
                // Coming back passes through inactive, so this locks before the cover lifts.
                if oldPhase == .background { store.lockIfOverdue() }

                if newPhase == .active {
                    // A file that was unreadable at launch is readable by now.
                    store.reload()
                    cover.hide()
                } else if needsCover(newPhase) {
                    cover.show()
                }
            }
    }

    /// Face ID makes the app inactive too. Nothing private is showing behind it.
    private func needsCover(_ phase: ScenePhase) -> Bool {
        guard router.selectedApp == .walletLeak || store.isUnlocked else { return false }
        return phase == .background || !store.isAuthenticating
    }
}

/// Hides the app from the app switcher and from the screenshot iOS keeps of it.
/// It is a window of its own because an overlay wouldn't cover open sheets.
@MainActor
private final class WalletLeakPrivacyCover {
    private var window: UIWindow?

    func show() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return
        }
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        cover.overrideUserInterfaceStyle = scene.windows.first?.overrideUserInterfaceStyle ?? .unspecified
        cover.rootViewController = UIHostingController(rootView: WalletLeakCoverView())
        cover.isHidden = false
        window = cover
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }
}

private struct WalletLeakCoverView: View {
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            Image(systemName: MiniApp.walletLeak.systemImage)
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }
}

private struct WalletLeakAccentModifier: ViewModifier {
    @Environment(WalletLeakSettings.self) private var settings

    func body(content: Content) -> some View {
        content.appAccent(settings.theme)
    }
}

extension View {
    func walletLeakEnvironment() -> some View {
        environment(WalletLeakSettings.shared)
            .environment(WalletLeakStore.shared)
            .environment(WalletLeakDesignStore.shared)
    }

    func walletLeakLifecycle() -> some View {
        modifier(WalletLeakLifecycleModifier())
    }

    /// Wallet Leak's settings can be opened while another app is selected, so its
    /// pages set their own accent. Pushed pages don't inherit it from each other.
    func walletLeakAccent() -> some View {
        modifier(WalletLeakAccentModifier())
    }
}
