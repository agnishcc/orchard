import Foundation
import ImageIO
import Observation
import UIKit

/// The bots added to the app, with their names and icons.
@MainActor
@Observable
final class BotQBotStore {
    static let shared = BotQBotStore(directory: BotQStorage.directory)

    /// Nil until the file is loaded, or until the first fetch if there is no file.
    private var document: BotQBotsDocument?
    private(set) var storageError: BotQStorageError?

    @ObservationIgnored
    private let file: BotQFileStore<BotQBotsDocument>

    @ObservationIgnored
    private let iconDirectory: URL

    @ObservationIgnored
    private var photoCache: [String: UIImage] = [:]

    init(directory: URL) {
        self.file = BotQFileStore(fileURL: directory.appendingPathComponent("bots.json"))
        self.iconDirectory = directory.appendingPathComponent("Icons", isDirectory: true)
        reload()
    }

    var bots: [BotQBot] {
        document?.bots ?? []
    }

    func contains(_ id: String) -> Bool {
        bots.contains { $0.id == id }
    }

    func bot(for id: String) -> BotQBot? {
        bots.first { $0.id == id }
    }

    /// The bot, or a stand-in when it isn't added.
    func displayBot(for id: String) -> BotQBot {
        bot(for: id) ?? BotQBot(id: id, name: id, type: .unregistered)
    }

    /// Reads the file if it hasn't been read yet.
    func reload() {
        guard document == nil else { return }
        do {
            document = try file.load()
            storageError = nil
        } catch {
            storageError = (error as? BotQStorageError) ?? .unreadable
        }
    }

    /// Adds every Hermes bot on the first successful fetch. Later fetches only
    /// refresh the type of bots already added.
    func reconcile(with profiles: [BotQProfile]) {
        reload()
        guard storageError == nil, !profiles.isEmpty else { return }
        guard var updated = document else {
            let hermes = profiles.filter { $0.botType == .hermes }.map { BotQBot(profile: $0) }
            try? save(document: BotQBotsDocument(bots: hermes))
            return
        }
        for index in updated.bots.indices {
            let id = updated.bots[index].id
            if let profile = profiles.first(where: { $0.id == id }) {
                updated.bots[index].type = profile.botType
            }
        }
        if updated != document {
            try? save(document: updated)
        }
    }

    /// Adds the bot, or replaces it if it is already added.
    func save(_ bot: BotQBot) throws {
        var updated = try loadedDocument()
        var previous: BotQBot?
        if let index = updated.bots.firstIndex(where: { $0.id == bot.id }) {
            previous = updated.bots[index]
            updated.bots[index] = bot
        } else {
            updated.bots.append(bot)
        }
        try save(document: updated)
        if let previous, previous.icon != bot.icon {
            deletePhoto(for: previous.icon)
        }
    }

    /// Forgets the bot in the app. Its messages on the server are untouched.
    func remove(id: String) throws {
        var updated = try loadedDocument()
        guard let index = updated.bots.firstIndex(where: { $0.id == id }) else { return }
        let removed = updated.bots.remove(at: index)
        try save(document: updated)
        deletePhoto(for: removed.icon)
    }

    /// Starts over with an empty file, keeping the damaged one beside it.
    func setAsideDamagedFile() throws {
        guard storageError == .corrupt else { return }
        try file.setAside()
        reload()
    }

    private func loadedDocument() throws -> BotQBotsDocument {
        reload()
        if let storageError { throw storageError }
        return document ?? BotQBotsDocument(bots: [])
    }

    private func save(document updated: BotQBotsDocument) throws {
        try file.save(updated)
        document = updated
    }

    // MARK: - Photos

    func photo(named fileName: String) -> UIImage? {
        if let cached = photoCache[fileName] { return cached }
        let image = UIImage(contentsOfFile: iconDirectory.appendingPathComponent(fileName).path)
        photoCache[fileName] = image
        return image
    }

    /// Stores a prepared picture and returns the icon that shows it.
    func storePhoto(_ pngData: Data) throws -> BotQBotIcon {
        let fileName = "\(UUID().uuidString.lowercased()).png"
        do {
            try FileManager.default.createDirectory(at: iconDirectory, withIntermediateDirectories: true)
            try pngData.write(
                to: iconDirectory.appendingPathComponent(fileName),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
        } catch {
            throw BotQStorageError.writeFailed(error.localizedDescription)
        }
        return .photo(fileName: fileName)
    }

    func deletePhoto(for icon: BotQBotIcon) {
        guard case .photo(let fileName) = icon else { return }
        photoCache[fileName] = nil
        try? FileManager.default.removeItem(at: iconDirectory.appendingPathComponent(fileName))
    }

    /// Crops a picture to a small square. Returns nil if the data isn't an image.
    static func iconPNG(from data: Data, side: CGFloat = 256) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(side * 3),
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = UIImage(cgImage: thumbnail)
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = max(side / image.size.width, side / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.pngData { _ in
            image.draw(
                in: CGRect(
                    x: (side - size.width) / 2,
                    y: (side - size.height) / 2,
                    width: size.width,
                    height: size.height
                )
            )
        }
    }
}
