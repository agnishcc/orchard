import SwiftUI
import UIKit

/// A bot's icon, wherever the bot appears.
struct BotQBotIconView: View {
    @Environment(BotQStore.self) private var store
    @Environment(BotQBotStore.self) private var bots
    @Environment(\.appAccentColor) private var accentColor

    let bot: BotQBot
    var size: CGFloat = 46
    /// Shown in place of the stored icon, for a photo that isn't saved yet.
    var unsavedPhoto: UIImage?

    var body: some View {
        content
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else if case .symbol(let name, let colorHex) = bot.icon {
            let color = Color(hexString: colorHex) ?? accentColor
            badge(color: color) {
                Image(systemName: name)
                    .font(.system(size: size * 0.42, weight: .semibold))
            }
        } else {
            let serverColor = Color(hexString: store.profile(for: bot.id)?.accentColorHex)
            badge(color: serverColor ?? accentColor) {
                Text(bot.initial)
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
            }
        }
    }

    private var image: UIImage? {
        if let unsavedPhoto { return unsavedPhoto }
        switch bot.icon {
        case .server: return store.avatarLoader.image(for: bot.id)
        case .photo(let fileName): return bots.photo(named: fileName)
        case .symbol: return nil
        }
    }

    private func badge<Glyph: View>(color: Color, @ViewBuilder glyph: () -> Glyph) -> some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.24), color.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            glyph()
                .foregroundStyle(color)
        }
    }
}

/// Marks bots that aren't Hermes profiles.
struct BotQBotTypeTag: View {
    let type: BotQBotType

    var body: some View {
        switch type {
        case .hermes: EmptyView()
        case .external: tag(Text("External"))
        case .unregistered: tag(Text("Unregistered"))
        }
    }

    private func tag(_ text: Text) -> some View {
        text
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

/// Explains saved data that can't be used, instead of showing it as empty.
struct BotQStorageProblemSection: View {
    let error: BotQStorageError
    let retry: () -> Void
    let startFresh: () throws -> Void

    @State private var showingConfirmation = false
    @State private var failureMessage: String?

    var body: some View {
        Section {
            Label {
                Text(failureMessage ?? description)
                    .font(.subheadline)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Button("Try Again", action: retry)
            if error == .corrupt {
                Button("Start Fresh…", role: .destructive) {
                    showingConfirmation = true
                }
                .confirmationDialog(
                    "Start fresh?",
                    isPresented: $showingConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Start Fresh", role: .destructive) {
                        do {
                            try startFresh()
                        } catch {
                            failureMessage = error.localizedDescription
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The damaged file is kept beside the new one, but BotQ can't show what was in it.")
                }
            }
        }
    }

    private var description: String {
        error == .corrupt
            ? String(localized: "BotQ's saved data is damaged. Nothing has been overwritten.")
            : error.localizedDescription
    }
}
