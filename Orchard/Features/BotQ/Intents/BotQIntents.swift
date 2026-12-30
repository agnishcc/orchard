import AppIntents
import Foundation

enum BotQIntentError: Error, CustomLocalizedStringResourceConvertible, Equatable {
    case failed(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .failed(let message): "\(message)"
        }
    }
}

/// Channels are plain text in Shortcuts, with your channels offered as choices.
/// An entity would reject text that matches no channel, and losing the message is
/// worse than filing it under Unassigned.
struct BotQChannelOptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [String] {
        await MainActor.run {
            BotQChannelStore.shared.reload()
            return BotQChannelStore.shared.channels.map(\.name)
        }
    }
}

struct AddToChannelIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Channel"
    static let description = IntentDescription(
        "Saves a message on this iPhone, in a BotQ channel. It is sent when the channel syncs."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Message")
    var message: String

    @Parameter(
        title: "Channel",
        description: "Pick a channel or pass its name. Unknown names are kept under Unassigned.",
        optionsProvider: BotQChannelOptionsProvider()
    )
    var channel: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$message) to \(\.$channel)")
    }

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = try await Self.execute(
            message: message,
            channel: channel,
            store: BotQChannelStore.shared
        )
        return .result(value: text, dialog: IntentDialog("\(text)"))
    }

    @MainActor
    static func execute(message: String, channel: String, store: BotQChannelStore) throws -> String {
        do {
            let saved = try store.add(text: message, channelName: channel)
            let warning = store.isOversized(saved)
                ? " " + String(localized: "It is too long to send until you shorten it.")
                : ""
            if let channelID = saved.channelID, let match = store.channel(for: channelID) {
                return String(localized: "Added to \(match.name).") + warning
            }
            return String(localized: "No channel called “\(channel)”. Saved under Unassigned.") + warning
        } catch {
            throw BotQIntentError.failed(error.localizedDescription)
        }
    }
}

struct SyncChannelIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync Channel"
    static let description = IntentDescription(
        "Sends a BotQ channel's waiting messages to its bot. Leave the channel empty to sync all of them."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(
        title: "Channel",
        description: "Leave empty to sync every channel.",
        optionsProvider: BotQChannelOptionsProvider()
    )
    var channel: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Sync \(\.$channel)")
    }

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = try await Self.execute(channel: channel, store: BotQChannelStore.shared)
        return .result(value: text, dialog: IntentDialog("\(text)"))
    }

    @MainActor
    static func execute(channel name: String?, store: BotQChannelStore) async throws -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var channelID: UUID?
        if !trimmed.isEmpty {
            do {
                try store.loadedDocument()
            } catch {
                throw BotQIntentError.failed(error.localizedDescription)
            }
            guard let match = store.channel(named: trimmed) else {
                throw BotQIntentError.failed(String(localized: "No channel called “\(trimmed)”."))
            }
            channelID = match.id
        }
        let summary = await store.sync(channelID: channelID)
        if summary.sentCount == 0 && summary.hadFailures {
            throw BotQIntentError.failed(summary.text)
        }
        return summary.text
    }
}
