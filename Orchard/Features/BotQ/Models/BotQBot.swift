import Foundation

enum BotQBotIcon: Codable, Equatable, Hashable, Sendable {
    /// The picture from the server, or the bot's initial if it has none.
    case server
    case symbol(name: String, colorHex: String)
    /// A picture chosen on this iPhone, stored in `BotQBotStore`'s icon folder.
    case photo(fileName: String)

    static let symbolNames = [
        "sparkles", "brain", "ellipsis.bubble.fill", "bubble.left.and.bubble.right.fill",
        "circle.hexagongrid.fill", "circle.grid.3x3.fill", "ellipsis", "person.2.fill",
        "cpu.fill", "terminal.fill", "wand.and.stars", "bolt.fill",
        "star.fill", "heart.fill", "creditcard.fill", "cart.fill",
        "house.fill", "calendar", "checklist", "envelope.fill",
        "bell.fill", "book.fill", "music.note", "globe",
        "cloud.fill", "leaf.fill", "flame.fill", "pawprint.fill",
    ]

    static let colorHexes = [
        "#0077CC", "#0D9488", "#059669", "#D97706",
        "#E11D48", "#7C3AED", "#4F46E5", "#6B7280",
    ]
}

/// A bot added to the app. Its name and icon belong to the app, not the server.
struct BotQBot: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: String
    var name: String
    var type: BotQBotType
    var icon: BotQBotIcon

    init(id: String, name: String, type: BotQBotType, icon: BotQBotIcon = .server) {
        self.id = id
        self.name = name
        self.type = type
        self.icon = icon
    }

    init(profile: BotQProfile) {
        self.init(id: profile.id, name: profile.displayName, type: profile.botType)
    }

    var initial: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "?"
    }
}

struct BotQBotsDocument: Codable, Equatable, Sendable {
    var bots: [BotQBot]
}
