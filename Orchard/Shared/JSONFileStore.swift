import Foundation

enum JSONFileError: LocalizedError, Equatable, Sendable {
    /// The file exists but can't be opened now, for example before the first unlock.
    case unreadable
    /// The file was read but its contents make no sense.
    case corrupt
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            String(localized: "Saved data can't be read right now. Unlock your iPhone and try again.")
        case .corrupt:
            String(localized: "Saved data is damaged. Open Orchard to fix it.")
        case .writeFailed(let detail):
            String(localized: "Couldn't save: \(detail)")
        }
    }
}

/// One JSON file that is never mistaken for empty: `load` returns nil only when
/// the file doesn't exist, and throws when it can't be read or decoded.
struct JSONFileStore<Value: Codable & Sendable>: Sendable {
    let fileURL: URL
    /// Makes the file unreadable whenever the iPhone is locked, instead of only
    /// until its first unlock after a restart.
    var isLockedWithPhone = false

    func load() throws -> Value? {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        } catch {
            throw JSONFileError.unreadable
        }
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            throw JSONFileError.corrupt
        }
    }

    func save(_ value: Value) throws {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try JSONEncoder().encode(value).write(
                to: fileURL,
                options: [
                    .atomic,
                    isLockedWithPhone ? .completeFileProtection : .completeFileProtectionUntilFirstUserAuthentication,
                ]
            )
        } catch {
            throw JSONFileError.writeFailed(error.localizedDescription)
        }
    }

    /// Renames the file so a new one can be started. Nothing is deleted.
    func setAside(now: Date = .now) throws {
        let name = fileURL.deletingPathExtension().lastPathComponent
        let stamp = Int(now.timeIntervalSince1970)
        let destination = fileURL.deletingLastPathComponent()
            .appendingPathComponent("\(name)-damaged-\(stamp).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: destination)
        } catch {
            throw JSONFileError.writeFailed(error.localizedDescription)
        }
    }
}

extension AppGroup {
    /// The folder a mini app keeps its files in.
    static func directory(named name: String) -> URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(name, isDirectory: true)
    }
}
