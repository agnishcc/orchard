import Foundation
import Observation

/// Every logged cigarette and the current price, in one file on this iPhone.
@MainActor
@Observable
final class CiggyStore {
    static let shared = CiggyStore(directory: AppGroup.directory(named: "Ciggy"))

    /// Nil until the file has been read. Nothing is written before then.
    private var document: CiggyDocument?
    private(set) var storageError: JSONFileError?

    @ObservationIgnored
    private let file: JSONFileStore<CiggyDocument>

    init(directory: URL) {
        file = JSONFileStore(fileURL: directory.appendingPathComponent("cigarettes.json"))
        reload()
    }

    /// Newest first.
    var entries: [CiggyEntry] {
        document?.entries ?? []
    }

    /// The price given to new entries.
    var pricePaise: Int64? {
        document?.pricePaise
    }

    // MARK: - Storage

    /// Reads the file if it hasn't been read yet.
    func reload() {
        _ = try? loadedDocument()
    }

    @discardableResult
    func loadedDocument() throws -> CiggyDocument {
        if let document { return document }
        do {
            let loaded = try file.load() ?? CiggyDocument()
            document = loaded
            storageError = nil
            return loaded
        } catch {
            storageError = (error as? JSONFileError) ?? .unreadable
            throw error
        }
    }

    /// Starts over with an empty file, keeping the damaged one beside it.
    func setAsideDamagedFile() throws {
        guard storageError == .corrupt else { return }
        try file.setAside()
        reload()
    }

    /// Applies a change only if it can be saved.
    @discardableResult
    private func mutate<T>(_ change: (inout CiggyDocument) throws -> T) throws -> T {
        var updated = try loadedDocument()
        let result = try change(&updated)
        updated.entries.sort { $0.smokedAt > $1.smokedAt }
        try file.save(updated)
        document = updated
        return result
    }

    // MARK: - Entries

    /// Logs one cigarette at the current price.
    @discardableResult
    func log(source: CiggyEntry.Source, at date: Date = .now) throws -> CiggyEntry {
        try mutate { document -> CiggyEntry in
            let entry = CiggyEntry(smokedAt: date, pricePaise: document.pricePaise, source: source)
            document.entries.append(entry)
            return entry
        }
    }

    /// Adds one that was missed, at a price the user has seen.
    func add(at date: Date, pricePaise: Int64?) throws {
        try mutate { document -> Void in
            document.entries.append(CiggyEntry(smokedAt: date, pricePaise: pricePaise, source: .app))
        }
    }

    func update(id: UUID, smokedAt: Date, pricePaise: Int64?) throws {
        try mutate { document -> Void in
            guard let index = document.entries.firstIndex(where: { $0.id == id }) else {
                throw CiggyError.entryNotFound
            }
            document.entries[index].smokedAt = CiggyEntry.wholeSecond(smokedAt)
            document.entries[index].pricePaise = pricePaise
        }
    }

    func delete(id: UUID) throws {
        try mutate { document -> Void in
            document.entries.removeAll { $0.id == id }
        }
    }

    /// Sets the price for entries logged from now on. Earlier ones keep theirs.
    func setPrice(_ paise: Int64?) throws {
        try mutate { document -> Void in
            document.pricePaise = paise
        }
    }

    // MARK: - Backup

    func exportBackup() throws -> Data {
        try CiggyBackup(loadedDocument()).encoded()
    }

    /// Adds the entries that aren't here yet. Nothing already here changes.
    func importBackup(_ data: Data) throws -> CiggyImportSummary {
        let backup = try CiggyBackup.decode(data)
        return try mutate { document -> CiggyImportSummary in
            var known = Set(document.entries.map(\.id))
            let new = backup.entries.filter { known.insert($0.id).inserted }
            document.entries += new
            document.pricePaise = document.pricePaise ?? backup.pricePaise
            return CiggyImportSummary(added: new.count, alreadyHere: backup.entries.count - new.count)
        }
    }
}
