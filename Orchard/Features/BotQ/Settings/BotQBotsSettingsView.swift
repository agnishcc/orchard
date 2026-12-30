import SwiftUI

/// Which of the server's bots appear in the app.
struct BotQBotsSettingsView: View {
    private struct EditorRequest: Identifiable {
        let bot: BotQBot
        let isNew: Bool
        var id: String { bot.id }
    }

    @Environment(BotQSettings.self) private var settings
    @Environment(BotQStore.self) private var store
    @Environment(BotQBotStore.self) private var bots
    @Environment(BotQChannelStore.self) private var channels

    @State private var editorRequest: EditorRequest?
    @State private var botToRemove: BotQBot?
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let problem = bots.storageError {
                StorageProblemSection(
                    appName: MiniApp.botq.title,
                    error: problem,
                    retry: { bots.reload() },
                    startFresh: { try bots.setAsideDamagedFile() }
                )
            } else {
                notAddedSection
                addedSection
            }
        }
        .navigationTitle("Bots")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await store.refreshHome(forceAvatars: true)
        }
        .sheet(item: $editorRequest) { request in
            BotQBotEditorSheet(bot: request.bot, isNew: request.isNew)
        }
        .confirmationDialog(
            "Remove \(botToRemove?.name ?? "")?",
            isPresented: Binding(
                get: { botToRemove != nil },
                set: { if !$0 { botToRemove = nil } }
            ),
            titleVisibility: .visible,
            presenting: botToRemove
        ) { bot in
            Button("Remove from App", role: .destructive) {
                remove(bot)
            }
            Button("Cancel", role: .cancel) {}
        } message: { bot in
            Text(removalMessage(for: bot))
        }
        .alert(
            "That Didn't Work",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var notAddedSection: some View {
        Section {
            if store.botsNotAdded.isEmpty {
                Text(notAddedPlaceholder)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.botsNotAdded) { profile in
                let bot = BotQBot(profile: profile)
                HStack(spacing: 12) {
                    row(bot, detail: detail(for: profile))
                    Button("Add") {
                        editorRequest = EditorRequest(bot: bot, isNew: true)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityLabel("Add \(bot.name)")
                }
            }
        } header: {
            Text("Not Added Yet")
        }
    }

    private var addedSection: some View {
        Section {
            if bots.bots.isEmpty {
                Text("No bots added.")
                    .foregroundStyle(.secondary)
            }
            ForEach(bots.bots) { bot in
                Button {
                    editorRequest = EditorRequest(bot: bot, isNew: false)
                } label: {
                    row(bot, detail: "@\(bot.id)")
                }
                .accessibilityHint("Edits the name and icon")
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Remove", role: .destructive) {
                        botToRemove = bot
                    }
                }
            }
        } header: {
            Text("Added")
        } footer: {
            Text("Tap a bot to change its name or icon. Swipe to remove it from the app.")
        }
    }

    private func row(_ bot: BotQBot, detail: String) -> some View {
        HStack(spacing: 12) {
            BotQBotIconView(bot: bot, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(bot.name)
                        .foregroundStyle(Color.primary)
                    BotQBotTypeTag(type: store.botType(of: bot))
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func detail(for profile: BotQProfile) -> String {
        profile.counts.pending > 0
            ? String(localized: "\(profile.counts.pending) pending")
            : "@\(profile.id)"
    }

    private var notAddedPlaceholder: String {
        if settings.connection == nil {
            return String(localized: "Connect to your server to see its bots.")
        }
        return store.connectionHealth.isConnected
            ? String(localized: "Every bot on your server is added.")
            : String(localized: "Pull down to check your server.")
    }

    private func removalMessage(for bot: BotQBot) -> String {
        let base = String(localized: "Its messages on the server are kept, and you can add it again.")
        let mapped = channels.channels(mappedTo: bot.id).map(\.name)
        guard !mapped.isEmpty else { return base }
        let names = mapped.formatted(.list(type: .and))
        return String(localized: "These channels will keep sending to it until you change them: \(names).") + " " + base
    }

    private func remove(_ bot: BotQBot) {
        do {
            try bots.remove(id: bot.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
