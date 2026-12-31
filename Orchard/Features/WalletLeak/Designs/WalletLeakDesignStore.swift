import CryptoKit
import Foundation
import Observation
import UIKit

/// Card designs and logos, downloaded from Emily's server and kept on the iPhone.
///
/// Every file is fetched whether or not a card uses it, so the server never learns which
/// cards are here.
@MainActor
@Observable
final class WalletLeakDesignStore {
    typealias File = WalletLeakCatalogue.File

    private struct Saved: Codable, Sendable {
        let catalogue: WalletLeakCatalogue
        let checkedAt: Date
    }

    static let shared = WalletLeakDesignStore(
        directory: AppGroup.directory(named: "WalletLeakDesigns"),
        connection: { EmilySettings.shared.resolveConnection() }
    )

    /// How often to look for changes while Wallet Leak is in use.
    private static let checkInterval: TimeInterval = 24 * 60 * 60
    private static let parallelDownloads = 6

    private var saved: Saved?
    private(set) var storageError: JSONFileError?
    private(set) var isRefreshing = false
    /// Why the last refresh failed.
    private(set) var errorMessage: String?
    /// By hash.
    private var images: [String: UIImage] = [:]

    @ObservationIgnored
    private var drawing: [String: Task<UIImage?, Never>] = [:]
    @ObservationIgnored
    private let directory: URL
    @ObservationIgnored
    private let file: JSONFileStore<Saved>
    @ObservationIgnored
    private let client: EmilyClient
    @ObservationIgnored
    private let connection: @MainActor () -> EmilyConnection?

    init(
        directory: URL,
        client: EmilyClient = EmilyClient(),
        connection: @escaping @MainActor () -> EmilyConnection?
    ) {
        self.directory = directory
        self.client = client
        self.connection = connection
        file = JSONFileStore(fileURL: directory.appendingPathComponent("catalogue.json"))
        reload()
    }

    /// Nil until the first download has finished.
    var catalogue: WalletLeakCatalogue? { saved?.catalogue }
    var checkedAt: Date? { saved?.checkedAt }

    private func reload() {
        guard saved == nil else { return }
        do {
            saved = try file.load()
            storageError = nil
        } catch {
            storageError = (error as? JSONFileError) ?? .unreadable
        }
    }

    // MARK: - Downloading

    /// Looks for changes if the last look was a day ago. Does nothing without a server.
    func refreshIfDue(now: Date = .now) async {
        reload()
        guard storageError == nil else { return }
        if let checkedAt, abs(now.timeIntervalSince(checkedAt)) < Self.checkInterval { return }
        await refresh(now: now)
    }

    /// Downloads again at the user's request, replacing a damaged list.
    func refreshNow() async {
        reload()
        do {
            if storageError == .corrupt { try file.setAside() }
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh(now: .now)
    }

    private func refresh(now: Date) async {
        guard storageError == nil, !isRefreshing, let connection = connection() else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let catalogue = try await client.cardResources(connection)
            try await download(catalogue.files, from: connection)
            let updated = Saved(catalogue: catalogue, checkedAt: now)
            // The new list goes live only once everything in it is here.
            try file.save(updated)
            saved = updated
            errorMessage = nil
            removeFiles(except: Set(catalogue.files.map(\.sha256)))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func download(_ files: Set<File>, from connection: EmilyConnection) async throws {
        // The hash becomes a file name.
        guard files.allSatisfy({ $0.sha256.count == 64 && $0.sha256.allSatisfy(\.isHexDigit) }) else {
            throw EmilyError.unreadableResponse
        }
        try prepareDirectory()
        let missing = files.filter { !FileManager.default.fileExists(atPath: svgURL($0).path) }
        let fetch: @Sendable (File) async throws -> (File, Data) = { [client] file in
            (file, try await client.cardResourceFile(connection, path: file.path))
        }
        try await withThrowingTaskGroup(of: (File, Data).self) { group in
            var waiting = missing.makeIterator()
            for _ in 0..<Self.parallelDownloads {
                if let file = waiting.next() { group.addTask { try await fetch(file) } }
            }
            while let (file, data) = try await group.next() {
                // Also catches a file that changed on the server after the list was sent.
                guard Self.hash(data) == file.sha256.lowercased() else { throw EmilyError.unreadableResponse }
                try write(data, to: svgURL(file))
                if let file = waiting.next() { group.addTask { try await fetch(file) } }
            }
        }
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Pictures

    /// The picture, if it has been drawn. Call `load` first.
    func image(_ file: File?) -> UIImage? {
        file.flatMap { images[$0.sha256] }
    }

    func load(_ files: [File]) async {
        for file in files where images[file.sha256] == nil {
            let task = drawing[file.sha256] ?? Task { await draw(file) }
            drawing[file.sha256] = task
            let image = await task.value
            drawing[file.sha256] = nil
            if images[file.sha256] == nil, let image { images[file.sha256] = image }
        }
    }

    /// Drawing an SVG is slow, so the result is kept beside it.
    private func draw(_ file: File) async -> UIImage? {
        let pngURL = pngURL(file)
        if let image = UIImage(contentsOfFile: pngURL.path) {
            return await image.byPreparingForDisplay()
        }
        let side = file.path.hasPrefix("cards/") ? 1200 : 480
        guard let svg = try? Data(contentsOf: svgURL(file)),
              let png = await SVGRenderer.png(from: svg, side: side),
              let image = UIImage(data: png) else {
            return nil
        }
        // Without it the picture is only drawn again next time.
        try? write(png, to: pngURL)
        return await image.byPreparingForDisplay()
    }

    // MARK: - Files

    private func svgURL(_ file: File) -> URL {
        directory.appendingPathComponent("\(file.sha256).svg")
    }

    private func pngURL(_ file: File) -> URL {
        directory.appendingPathComponent("\(file.sha256).png")
    }

    /// Everything here can be downloaded again, so it stays out of iCloud backups.
    private func prepareDirectory() throws {
        do {
            var folder = directory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        } catch {
            throw JSONFileError.writeFailed(error.localizedDescription)
        }
    }

    private func write(_ data: Data, to url: URL) throws {
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            throw JSONFileError.writeFailed(error.localizedDescription)
        }
    }

    /// Clears out pictures the server no longer lists.
    private func removeFiles(except hashes: Set<String>) {
        images = images.filter { hashes.contains($0.key) }
        let contents = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for url in contents ?? [] where ["svg", "png"].contains(url.pathExtension) {
            if !hashes.contains(url.deletingPathExtension().lastPathComponent) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
