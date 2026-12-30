import SwiftUI

struct BotQChannelDetailView: View {
    @Environment(BotQChannelStore.self) private var channels
    @Environment(BotQBotStore.self) private var bots
    @Environment(\.dismiss) private var dismiss

    let channelID: UUID

    @State private var showingEditor = false
    @State private var showingNewMessage = false
    @State private var showingDeleteConfirmation = false
    @State private var editingMessage: BotQOutboxMessage?
    @State private var batchToRelease: BotQFrozenBatch?
    @State private var lastSync: BotQSyncSummary?
    @State private var errorMessage: String?

    private var waiting: [BotQOutboxMessage] {
        channels.waitingMessages(in: channelID)
    }

    var body: some View {
        Group {
            if let channel = channels.channel(for: channelID) {
                content(channel)
            } else {
                ContentUnavailableView("Channel Deleted", systemImage: "number")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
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

    private func content(_ channel: BotQChannel) -> some View {
        List {
            routeSection(channel)
            // While a sync runs, its own send is briefly unconfirmed too.
            if !channels.isSyncing {
                ForEach(channels.unconfirmedBatches(in: channelID)) { batch in
                    unconfirmedSection(batch)
                }
            }
            messagesSection
            syncSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(channel.name)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showingNewMessage = true
                } label: {
                    Label("Add Message", systemImage: "plus")
                }
                Menu {
                    Button("Edit Channel", systemImage: "pencil") {
                        showingEditor = true
                    }
                    Button("Delete Channel", systemImage: "trash", role: .destructive) {
                        showingDeleteConfirmation = true
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            BotQChannelEditorSheet(channel: channel)
        }
        .sheet(isPresented: $showingNewMessage) {
            BotQChannelMessageSheet(channelID: channelID)
        }
        .sheet(item: $editingMessage) { message in
            BotQChannelMessageSheet(message: message)
        }
        .confirmationDialog(
            "Delete “\(channel.name)”?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            if waiting.isEmpty {
                Button("Delete Channel", role: .destructive) {
                    deleteChannel(keepingMessages: false)
                }
            } else {
                Button("Move Messages to Unassigned") {
                    deleteChannel(keepingMessages: true)
                }
                Button("Delete Channel and Messages", role: .destructive) {
                    deleteChannel(keepingMessages: false)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if waiting.isEmpty {
                Text("Shortcuts that use this channel will save to Unassigned.")
            } else {
                Text("It has \(waiting.count) unsent messages.")
            }
        }
        .confirmationDialog(
            "Stop confirming this send?",
            isPresented: Binding(
                get: { batchToRelease != nil },
                set: { if !$0 { batchToRelease = nil } }
            ),
            titleVisibility: .visible,
            presenting: batchToRelease
        ) { batch in
            Button("Make Messages Editable", role: .destructive) {
                perform { try channels.releaseBatch(id: batch.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("If the bot already received these messages, it will get them again on the next sync.")
        }
    }

    private func routeSection(_ channel: BotQChannel) -> some View {
        let bot = bots.displayBot(for: channel.botID)
        return Section {
            Button {
                showingEditor = true
            } label: {
                HStack(spacing: 12) {
                    BotQBotIconView(bot: bot, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("To \(bot.name)")
                            .foregroundStyle(.primary)
                        Text("Sent as “\(channel.slug)”")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityHint("Edits the channel")
        } footer: {
            if !bots.contains(channel.botID) {
                Text("This bot isn't added to the app. Messages still go to it.")
            }
        }
    }

    private func unconfirmedSection(_ batch: BotQFrozenBatch) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Unconfirmed: \(batch.messageIDs.count) to @\(batch.botID)")
                    if let lastError = batch.lastError {
                        Text(lastError)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: "questionmark.circle.fill")
                    .foregroundStyle(.orange)
            }
            Button("Stop Confirming…", role: .destructive) {
                batchToRelease = batch
            }
        } footer: {
            Text("The server may have these already. The next sync repeats the same send, and the server ignores it if it's a duplicate.")
        }
    }

    private var messagesSection: some View {
        Section("Waiting") {
            if waiting.isEmpty {
                Text("No messages waiting.")
                    .foregroundStyle(.secondary)
            }
            ForEach(waiting) { message in
                let isLocked = channels.isLocked(message.id)
                Button {
                    editingMessage = message
                } label: {
                    BotQOutboxMessageRow(
                        message: message,
                        isLocked: isLocked,
                        isOversized: channels.isOversized(message)
                    )
                }
                .disabled(isLocked)
                .swipeActions(edge: .trailing) {
                    if !isLocked {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            perform { try channels.deleteMessage(id: message.id) }
                        }
                    }
                }
            }
        }
    }

    private var syncSection: some View {
        Section {
            BotQSyncButton(title: "Sync", waitingCount: waiting.count) {
                lastSync = await channels.sync(channelID: channelID)
            }
        } footer: {
            if let lastSync {
                Text(lastSync.text)
                    .foregroundStyle(lastSync.hadFailures ? Color.orange : Color.secondary)
            }
        }
    }

    private func deleteChannel(keepingMessages: Bool) {
        perform {
            try channels.deleteChannel(id: channelID, keepingMessages: keepingMessages)
            dismiss()
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct BotQOutboxMessageRow: View {
    let message: BotQOutboxMessage
    var isLocked = false
    var isOversized = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(message.text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
            HStack(spacing: 6) {
                if isLocked {
                    Image(systemName: "lock.fill")
                        .accessibilityLabel("Unconfirmed")
                }
                Text(message.createdAt.formatted(date: .abbreviated, time: .shortened))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var problem: String? {
        if isOversized {
            return String(localized: "Too long to send. Shorten it to under 64 KB.")
        }
        return message.lastError
    }
}
