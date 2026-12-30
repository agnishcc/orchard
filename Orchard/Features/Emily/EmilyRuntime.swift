import SwiftUI

private struct EmilyLifecycleModifier: ViewModifier {
    @Environment(EmilyStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await store.refreshIfStale()
            }
    }
}

private struct EmilyAccentModifier: ViewModifier {
    @Environment(EmilySettings.self) private var settings

    func body(content: Content) -> some View {
        content.appAccent(settings.theme)
    }
}

extension View {
    func emilyEnvironment() -> some View {
        environment(EmilySettings.shared)
            .environment(EmilyStore.shared)
    }

    func emilyLifecycle() -> some View {
        modifier(EmilyLifecycleModifier())
    }

    /// Emily's settings can be opened while another app is selected, so its pages
    /// set their own accent. Pushed pages don't inherit it from each other.
    func emilyAccent() -> some View {
        modifier(EmilyAccentModifier())
    }
}
