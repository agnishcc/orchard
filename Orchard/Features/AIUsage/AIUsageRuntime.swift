import SwiftUI

private struct AIUsageLifecycleModifier: ViewModifier {
    @Environment(AIUsageStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await store.loadIfStale()
            }
    }
}

private struct AIUsageAccentModifier: ViewModifier {
    @Environment(AIUsageSettings.self) private var settings

    func body(content: Content) -> some View {
        content.appAccent(settings.theme)
    }
}

extension View {
    func aiUsageEnvironment() -> some View {
        environment(AIUsageSettings.shared)
            .environment(AIUsageStore.shared)
            .environment(AIUsageStatsStore.shared)
            .environment(AIUsageIconStore.shared)
    }

    func aiUsageLifecycle() -> some View {
        modifier(AIUsageLifecycleModifier())
    }

    /// AI Usage's settings can be opened while another app is selected, so its pages
    /// set their own accent. Pushed pages don't inherit it from each other.
    func aiUsageAccent() -> some View {
        modifier(AIUsageAccentModifier())
    }
}
