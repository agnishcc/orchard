import Foundation
import Observation
import UIKit

/// Maps known provider IDs to bundled asset catalog names.
/// Unknown server IDs return nil so views fall back to a generic symbol.
enum AIUsageBundledIcon {
    private struct Pair {
        let color: String
        let monochrome: String
    }

    private static let table: [String: Pair] = [
        "claude": Pair(color: "AIUsageProviderClaudeColor", monochrome: "AIUsageProviderClaudeMono"),
        "antigravity": Pair(color: "AIUsageProviderAntigravityColor", monochrome: "AIUsageProviderAntigravityMono"),
        "codex": Pair(color: "AIUsageProviderCodexColor", monochrome: "AIUsageProviderCodexMono"),
        "opencode-go": Pair(color: "AIUsageProviderOpenCodeColor", monochrome: "AIUsageProviderOpenCodeMono"),
        "minimax": Pair(color: "AIUsageProviderMiniMaxColor", monochrome: "AIUsageProviderMiniMaxMono"),
        "gemini": Pair(color: "AIUsageProviderGeminiColor", monochrome: "AIUsageProviderGeminiMono"),
    ]

    static var knownProviderIDs: [String] {
        Array(table.keys).sorted()
    }

    static func normalizedID(_ providerID: String) -> String {
        providerID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func hasBundledIcon(for providerID: String) -> Bool {
        table[normalizedID(providerID)] != nil
    }

    static func assetName(for providerID: String, style: AIUsageIconStyle) -> String? {
        guard let pair = table[normalizedID(providerID)] else { return nil }
        switch style {
        case .color: return pair.color
        case .monochrome: return pair.monochrome
        }
    }
}

private struct AIUsageCustomIconsDocument: Codable, Equatable, Sendable {
    var version = 1
    var filesByProviderID: [String: String]
}

/// Persists optional user-picked custom images for AI Usage providers.
@MainActor
@Observable
final class AIUsageIconStore {
    static let shared = AIUsageIconStore(directory: AppGroup.directory(named: "AIUsage"))

    private var document: AIUsageCustomIconsDocument?
    private(set) var storageError: JSONFileError?

    @ObservationIgnored
    private let file: JSONFileStore<AIUsageCustomIconsDocument>

    @ObservationIgnored
    private let iconDirectory: URL

    @ObservationIgnored
    private var imageCache: [String: UIImage] = [:]

    init(directory: URL) {
        self.file = JSONFileStore(fileURL: directory.appendingPathComponent("icons.json"))
        self.iconDirectory = directory.appendingPathComponent("Icons", isDirectory: true)
        reload()
    }

    var customProviderIDs: [String] {
        Array((document?.filesByProviderID ?? [:]).keys).sorted()
    }

    func hasCustomIcon(for providerID: String) -> Bool {
        document?.filesByProviderID[AIUsageBundledIcon.normalizedID(providerID)] != nil
    }

    func customImage(for providerID: String) -> UIImage? {
        let key = AIUsageBundledIcon.normalizedID(providerID)
        guard let fileName = document?.filesByProviderID[key] else { return nil }
        if let cached = imageCache[fileName] { return cached }
        let image = UIImage(contentsOfFile: iconDirectory.appendingPathComponent(fileName).path)
        imageCache[fileName] = image
        return image
    }

    /// Reads the file if it hasn't been read yet.
    func reload() {
        guard document == nil else { return }
        do {
            document = try file.load()
            storageError = nil
        } catch {
            storageError = (error as? JSONFileError) ?? .unreadable
        }
    }

    /// Saves a prepared PNG as the custom icon for `providerID`.
    func setCustomIcon(_ pngData: Data, for providerID: String) throws {
        var updated = try loadedDocument()
        let key = AIUsageBundledIcon.normalizedID(providerID)
        let previous = updated.filesByProviderID[key]
        let fileName = "\(UUID().uuidString.lowercased()).png"
        let destination = iconDirectory.appendingPathComponent(fileName)
        do {
            try FileManager.default.createDirectory(at: iconDirectory, withIntermediateDirectories: true)
            try pngData.write(
                to: destination,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
        } catch {
            throw JSONFileError.writeFailed(error.localizedDescription)
        }

        updated.filesByProviderID[key] = fileName
        do {
            try save(document: updated)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }

        if let previous, previous != fileName {
            deleteFile(named: previous)
        }
    }

    /// Removes the custom icon for `providerID`, reverting to the bundled or fallback icon.
    func removeCustomIcon(for providerID: String) throws {
        var updated = try loadedDocument()
        let key = AIUsageBundledIcon.normalizedID(providerID)
        guard let removed = updated.filesByProviderID.removeValue(forKey: key) else { return }
        try save(document: updated)
        deleteFile(named: removed)
    }

    /// Starts over with an empty file, keeping the damaged one beside it.
    func setAsideDamagedFile() throws {
        guard storageError == .corrupt else { return }
        try file.setAside()
        reload()
    }

    private func loadedDocument() throws -> AIUsageCustomIconsDocument {
        reload()
        if let storageError { throw storageError }
        return document ?? AIUsageCustomIconsDocument(filesByProviderID: [:])
    }

    private func save(document updated: AIUsageCustomIconsDocument) throws {
        try file.save(updated)
        document = updated
    }

    private func deleteFile(named fileName: String) {
        imageCache[fileName] = nil
        try? FileManager.default.removeItem(at: iconDirectory.appendingPathComponent(fileName))
    }
}
