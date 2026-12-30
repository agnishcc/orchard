import SwiftUI

private struct CiggyLifecycleModifier: ViewModifier {
    @Environment(CiggyStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, newPhase in
                // A file that was locked at launch is readable by now.
                if newPhase == .active { store.reload() }
            }
    }
}

private struct CiggyAccentModifier: ViewModifier {
    @Environment(CiggySettings.self) private var settings

    func body(content: Content) -> some View {
        content.appAccent(settings.theme)
    }
}

extension View {
    func ciggyEnvironment() -> some View {
        environment(CiggySettings.shared)
            .environment(CiggyStore.shared)
    }

    func ciggyLifecycle() -> some View {
        modifier(CiggyLifecycleModifier())
    }

    /// Ciggy's settings can be opened while another app is selected, so its pages
    /// set their own accent. Pushed pages don't inherit it from each other.
    func ciggyAccent() -> some View {
        modifier(CiggyAccentModifier())
    }
}
