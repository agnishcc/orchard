import SwiftUI

private struct BotQLifecycleModifier: ViewModifier {
    @Environment(BotQStore.self) private var store
    @Environment(BotQBotStore.self) private var bots
    @Environment(BotQChannelStore.self) private var channels
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task {
                await store.refreshOnFirstOpenIfNeeded()
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                // A file that was locked at launch is readable by now.
                bots.reload()
                channels.reload()
                await store.refreshIfStaleOnForegroundReturn()
                while !Task.isCancelled {
                    let delaySeconds = max(1.0, store.nextAutoFetchDelaySeconds())
                    do {
                        try await Task.sleep(for: .seconds(delaySeconds))
                    } catch {
                        break
                    }
                    guard !Task.isCancelled else { break }
                    if store.nextAutoFetchDelaySeconds() > 1.0 {
                        continue
                    }
                    await store.performForegroundAutoFetch()
                }
            }
    }
}

private struct BotQAccentModifier: ViewModifier {
    @Environment(BotQSettings.self) private var settings

    func body(content: Content) -> some View {
        content.appAccent(settings.theme)
    }
}

extension View {
    func botqEnvironment() -> some View {
        environment(BotQSettings.shared)
            .environment(BotQStore.shared)
            .environment(BotQBotStore.shared)
            .environment(BotQChannelStore.shared)
    }

    func botqLifecycle() -> some View {
        modifier(BotQLifecycleModifier())
    }

    /// BotQ's settings can be opened while another app is selected, so its pages
    /// set their own accent. Pushed pages don't inherit it from each other.
    func botqAccent() -> some View {
        modifier(BotQAccentModifier())
    }
}
