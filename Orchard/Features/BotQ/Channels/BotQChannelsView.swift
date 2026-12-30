import SwiftUI
import UIKit

struct BotQChannelsView: View {
    private enum Route: Hashable {
        case channel(UUID)
        case unassigned
    }

    @Environment(BotQChannelStore.self) private var channels
    @Environment(BotQBotStore.self) private var bots
    @Environment(\.appAccentColor) private var accentColor

    @State private var showingNewChannel = false
    @State private var lastSync: BotQSyncSummary?

    private var sendableCount: Int {
        channels.waitingCount - channels.unassignedMessages.count
    }

    var body: some View {
        NavigationStack {
            List {
                if let problem = channels.storageError {
                    StorageProblemSection(
                        appName: MiniApp.botq.title,
                        error: problem,
                        retry: { channels.reload() },
                        startFresh: { try channels.setAsideDamagedFile() }
                    )
                } else if channels.channels.isEmpty && channels.unassignedMessages.isEmpty {
                    emptyState
                } else {
                    if !channels.unassignedMessages.isEmpty {
                        unassignedSection
                    }
                    channelsSection
                    syncSection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Channels")
            .appSwitcherToolbar()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingNewChannel = true
                    } label: {
                        Label("New Channel", systemImage: "plus")
                    }
                    .disabled(channels.storageError != nil)
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .channel(let id): BotQChannelDetailView(channelID: id)
                case .unassigned: BotQUnassignedView()
                }
            }
            .sheet(isPresented: $showingNewChannel) {
                BotQChannelEditorSheet()
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Channels", systemImage: "number")
        } description: {
            Text("A channel sends messages to one bot. Add messages here or with the Add to Channel shortcut.")
        } actions: {
            Button {
                showingNewChannel = true
            } label: {
                Text("New Channel")
                    .fontWeight(.semibold)
            }
            .liquidGlassPrimary()
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
    }

    private var unassignedSection: some View {
        Section {
            NavigationLink(value: Route.unassigned) {
                Label {
                    LabeledContent("Unassigned", value: "\(channels.unassignedMessages.count)")
                } icon: {
                    Image(systemName: "questionmark.folder")
                        .foregroundStyle(.orange)
                }
            }
        } footer: {
            Text("These arrived for a channel that doesn't exist. They aren't sent until you move them.")
        }
    }

    private var channelsSection: some View {
        Section {
            ForEach(channels.channels) { channel in
                NavigationLink(value: Route.channel(channel.id)) {
                    channelRow(channel)
                }
            }
        }
    }

    private func channelRow(_ channel: BotQChannel) -> some View {
        let bot = bots.displayBot(for: channel.botID)
        let waiting = channels.waitingMessages(in: channel.id)
        return HStack(spacing: 12) {
            BotQBotIconView(bot: bot, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(channel.name)
                    .font(.body.weight(.semibold))
                Text("To \(bot.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if waiting.contains(where: { $0.lastError != nil }) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Has messages that couldn't be sent")
            }
            if !waiting.isEmpty {
                Text("\(waiting.count) waiting")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(accentColor)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var syncSection: some View {
        Section {
            BotQSyncButton(title: "Sync All", waitingCount: sendableCount) {
                lastSync = await channels.sync()
            }
        } footer: {
            if let lastSync {
                Text(lastSync.text)
                    .foregroundStyle(lastSync.hadFailures ? Color.orange : Color.secondary)
            }
        }
    }
}

struct BotQSyncButton: View {
    @Environment(BotQChannelStore.self) private var channels

    let title: LocalizedStringKey
    let waitingCount: Int
    let action: @MainActor () async -> Void

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            HStack {
                Label(title, systemImage: "paperplane.fill")
                Spacer()
                if channels.isSyncing {
                    ProgressView()
                }
            }
        }
        .disabled(channels.isSyncing || waitingCount == 0)
    }
}
