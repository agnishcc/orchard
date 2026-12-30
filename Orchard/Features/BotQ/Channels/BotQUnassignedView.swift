import SwiftUI

/// Messages that named a channel that doesn't exist, grouped by that name.
struct BotQUnassignedView: View {
    private struct NewChannelRequest: Identifiable {
        let id = UUID()
        let name: String
        let messageIDs: Set<UUID>
    }

    private struct NameGroup: Identifiable {
        let name: String
        let messages: [BotQOutboxMessage]
        var id: String { name }
    }

    @Environment(BotQChannelStore.self) private var channels

    @State private var editingMessage: BotQOutboxMessage?
    @State private var newChannelRequest: NewChannelRequest?
    @State private var errorMessage: String?

    private var groups: [NameGroup] {
        Dictionary(grouping: channels.unassignedMessages) { $0.requestedChannel ?? "" }
            .map { NameGroup(name: $0.key, messages: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            if groups.isEmpty {
                ContentUnavailableView("Nothing Unassigned", systemImage: "checkmark.circle")
                    .listRowBackground(Color.clear)
            }
            ForEach(groups) { group in
                Section {
                    ForEach(group.messages) { message in
                        Button {
                            editingMessage = message
                        } label: {
                            BotQOutboxMessageRow(message: message)
                        }
                        .contextMenu {
                            moveButtons(name: group.name, messageIDs: [message.id])
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                perform { try channels.deleteMessage(id: message.id) }
                            }
                        }
                    }
                    Menu {
                        moveButtons(name: group.name, messageIDs: Set(group.messages.map(\.id)))
                    } label: {
                        Label("Move All to Channel", systemImage: "folder")
                    }
                } header: {
                    if group.name.isEmpty {
                        Text("No channel given")
                    } else {
                        Text(verbatim: "“\(group.name)”")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Unassigned")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingMessage) { message in
            BotQChannelMessageSheet(message: message)
        }
        .sheet(item: $newChannelRequest) { request in
            BotQChannelEditorSheet(suggestedName: request.name, movingMessages: request.messageIDs)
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

    @ViewBuilder
    private func moveButtons(name: String, messageIDs: Set<UUID>) -> some View {
        ForEach(channels.channels) { channel in
            Button(channel.name) {
                perform { try channels.moveMessages(ids: messageIDs, to: channel.id) }
            }
        }
        Button("New Channel…", systemImage: "plus") {
            newChannelRequest = NewChannelRequest(name: name, messageIDs: messageIDs)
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
