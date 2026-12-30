import SwiftUI

/// Creates a channel, or edits one.
struct BotQChannelEditorSheet: View {
    @Environment(BotQChannelStore.self) private var channels
    @Environment(BotQBotStore.self) private var bots
    @Environment(BotQStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let channel: BotQChannel?
    private let movingMessages: Set<UUID>

    @State private var name: String
    @State private var botID: String
    @State private var errorMessage: String?

    init(channel: BotQChannel? = nil, suggestedName: String = "", movingMessages: Set<UUID> = []) {
        self.channel = channel
        self.movingMessages = movingMessages
        _name = State(initialValue: channel?.name ?? suggestedName)
        _botID = State(initialValue: channel?.botID ?? "")
    }

    /// Bots that accept messages, plus the current one even if it isn't added.
    private var choices: [BotQBot] {
        var result = bots.bots.filter { store.botType(of: $0) != .unregistered }
        if let channel, !result.contains(where: { $0.id == channel.botID }) {
            result.append(bots.displayBot(for: channel.botID))
        }
        return result
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                } footer: {
                    if let slug = BotQChannel.slug(for: name) {
                        Text("The bot sees this as “\(slug)”.")
                    } else {
                        Text("Use at least one letter or digit.")
                    }
                }

                Section {
                    if choices.isEmpty {
                        Text("Add a bot in Settings → BotQ → Bots first.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Bot", selection: $botID) {
                            if botID.isEmpty {
                                Text("Choose").tag("")
                            }
                            ForEach(choices) { bot in
                                Text(bot.name).tag(bot.id)
                            }
                        }
                    }
                } footer: {
                    if channel != nil {
                        Text("Unsent messages go to the bot you choose here.")
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(channel == nil ? "New Channel" : "Edit Channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(botID.isEmpty || BotQChannel.slug(for: name) == nil)
                }
            }
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        do {
            if let channel {
                try channels.updateChannel(id: channel.id, name: name, botID: botID)
            } else {
                let created = try channels.createChannel(name: name, botID: botID)
                if !movingMessages.isEmpty {
                    try channels.moveMessages(ids: movingMessages, to: created.id)
                }
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Adds a message to a channel, or edits one that hasn't been sent.
struct BotQChannelMessageSheet: View {
    @Environment(BotQChannelStore.self) private var channels
    @Environment(\.dismiss) private var dismiss

    private let channelID: UUID?
    private let message: BotQOutboxMessage?

    @State private var text: String
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool

    init(channelID: UUID) {
        self.channelID = channelID
        self.message = nil
        _text = State(initialValue: "")
    }

    init(message: BotQOutboxMessage) {
        self.channelID = message.channelID
        self.message = message
        _text = State(initialValue: message.text)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 180)
                        .focused($isFocused)
                        .accessibilityLabel("Message")
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(message == nil ? "New Message" : "Edit Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { isFocused = true }
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        do {
            if let message {
                try channels.updateMessage(id: message.id, text: text)
            } else {
                try channels.add(text: text, channelID: channelID)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
