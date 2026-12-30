import Foundation

struct CiggyEntry: Codable, Identifiable, Equatable, Sendable {
    enum Source: String, Codable, Sendable {
        case app
        case shortcut
    }

    let id: UUID
    var smokedAt: Date
    /// What this one cost when it was logged. Nil if no price was known.
    var pricePaise: Int64?
    let source: Source

    /// Times are kept to the second, which is what a backup stores.
    init(id: UUID = UUID(), smokedAt: Date, pricePaise: Int64?, source: Source) {
        self.id = id
        self.smokedAt = Self.wholeSecond(smokedAt)
        self.pricePaise = pricePaise
        self.source = source
    }

    static func wholeSecond(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }
}

struct CiggyDocument: Codable, Equatable, Sendable {
    /// The price given to new entries. Existing entries keep their own.
    var pricePaise: Int64?
    /// Newest first.
    var entries: [CiggyEntry] = []
}

enum CiggyPrice {
    /// ₹10,000 for one cigarette catches a slipped decimal point.
    static let maxPaise: Int64 = 1_000_000

    static func format(_ paise: Int64) -> String {
        EmilyMoney.format(paise)
    }

    /// Text for a price field. Empty when there is no price.
    static func editable(_ paise: Int64?) -> String {
        paise.map { EmilyMoney.editable($0) } ?? ""
    }

    /// Reads a price field. An empty one means no price.
    static func parse(_ raw: String, decimalSeparator: Character = EmilyMoney.localSeparator) throws -> Int64? {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let paise = EmilyMoney.parseFee(raw, decimalSeparator: decimalSeparator), isValid(paise) else {
            throw CiggyError.invalidPrice
        }
        return paise
    }

    static func isValid(_ paise: Int64) -> Bool {
        (0...maxPaise).contains(paise)
    }
}

enum CiggyError: LocalizedError, Equatable, Sendable {
    case invalidPrice
    case entryNotFound
    case notABackup
    case newerBackup

    var errorDescription: String? {
        switch self {
        case .invalidPrice:
            String(localized: "Enter a price up to \(CiggyPrice.format(CiggyPrice.maxPaise)), such as 18 or 18.50.")
        case .entryNotFound:
            String(localized: "That entry has already been deleted.")
        case .notABackup:
            String(localized: "That file isn't a Ciggy backup, or it is damaged. Nothing was imported.")
        case .newerBackup:
            String(localized: "That backup is from a newer version of Orchard. Update Orchard, then import it.")
        }
    }
}
