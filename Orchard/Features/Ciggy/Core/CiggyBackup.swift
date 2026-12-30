import Foundation

/// The exported file.
struct CiggyBackup: Codable, Equatable, Sendable {
    static let format = "orchard.ciggy"
    static let currentVersion = 1

    let format: String
    let version: Int
    let pricePaise: Int64?
    let entries: [CiggyEntry]

    private struct Header: Decodable {
        let format: String
        let version: Int
    }

    init(_ document: CiggyDocument) {
        format = Self.format
        version = Self.currentVersion
        pricePaise = document.pricePaise
        entries = document.entries
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> CiggyBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // The header goes first: a newer version may hold entries this one can't read.
        guard let header = try? decoder.decode(Header.self, from: data), header.format == format else {
            throw CiggyError.notABackup
        }
        guard header.version <= currentVersion else { throw CiggyError.newerBackup }
        guard let backup = try? decoder.decode(CiggyBackup.self, from: data) else {
            throw CiggyError.notABackup
        }
        let prices = backup.entries.compactMap(\.pricePaise) + [backup.pricePaise].compactMap { $0 }
        guard prices.allSatisfy(CiggyPrice.isValid) else { throw CiggyError.notABackup }
        return backup
    }
}

struct CiggyImportSummary: Equatable, Sendable {
    let added: Int
    let alreadyHere: Int

    var text: String {
        let addedText = added == 1
            ? String(localized: "Added 1 entry.")
            : String(localized: "Added \(added) entries.")
        guard alreadyHere > 0 else { return addedText }
        return addedText + " " + String(localized: "\(alreadyHere) already here, left unchanged.")
    }
}
