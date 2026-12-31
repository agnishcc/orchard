import Foundation

/// What Face ID protects. Never written to disk unencrypted.
struct WalletLeakDetails: Codable, Equatable, Sendable {
    /// Digits only.
    var number: String
    /// `MM/YY`, or empty if the card has none.
    var expiry: String
    var cvv: String
    /// The name printed on the card.
    var holder: String
}

/// A whole card with nothing hidden. It exists only in memory and inside an
/// encrypted backup.
struct WalletLeakContents: Codable, Equatable, Sendable {
    let id: UUID
    var bank: String
    var nickname: String
    var network: WalletLeakNetwork
    var style: WalletLeakStyle
    /// In `WalletLeakCatalogue`. Nil when the bank or design isn't from there.
    var bankID: String?
    var designID: String?
    var details: WalletLeakDetails

    func validate() throws {
        guard !bank.isEmpty else { throw WalletLeakError.bankMissing }
        guard WalletLeakNumber.isValidLength(details.number) else { throw WalletLeakError.invalidNumber }
        guard details.expiry.isEmpty || WalletLeakExpiry.isValid(details.expiry) else {
            throw WalletLeakError.invalidExpiry
        }
        guard details.cvv.isEmpty || WalletLeakNumber.isCVV(details.cvv) else {
            throw WalletLeakError.invalidCVV
        }
    }
}

/// A saved card. Everything but `sealed` is shown without Face ID.
struct WalletLeakCard: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let bank: String
    let nickname: String
    let network: WalletLeakNetwork
    let style: WalletLeakStyle
    let bankID: String?
    let designID: String?
    let lastFour: String
    /// The encrypted `WalletLeakDetails`.
    let sealed: Data
}

struct WalletLeakDocument: Codable, Equatable, Sendable {
    /// In display order.
    var cards: [WalletLeakCard] = []
}

enum WalletLeakNetwork: String, Codable, CaseIterable, Identifiable, Sendable {
    case visa
    case mastercard
    case rupay
    case amex
    case diners
    case discover
    case jcb
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .visa: "Visa"
        case .mastercard: "Mastercard"
        case .rupay: "RuPay"
        case .amex: "American Express"
        case .diners: "Diners Club"
        case .discover: "Discover"
        case .jcb: "JCB"
        case .other: String(localized: "Other")
        }
    }

    /// The network a number belongs to, judged by its first digits. RuPay shares
    /// some ranges with Discover and JCB and wins those, except 6011.
    static func detect(_ digits: String) -> WalletLeakNetwork {
        func leading(_ count: Int) -> Int {
            digits.count >= count ? Int(digits.prefix(count)) ?? -1 : -1
        }
        if leading(1) == 4 { return .visa }
        if [34, 37].contains(leading(2)) { return .amex }
        if (51...55).contains(leading(2)) || (2221...2720).contains(leading(4)) { return .mastercard }
        if leading(4) == 6011 || (644...649).contains(leading(3)) { return .discover }
        if [60, 65, 81, 82].contains(leading(2)) || [508, 353, 356].contains(leading(3)) { return .rupay }
        if (3528...3589).contains(leading(4)) { return .jcb }
        if [36, 38, 39].contains(leading(2)) || (300...305).contains(leading(3)) { return .diners }
        return .other
    }
}

enum WalletLeakNumber {
    static let lengths = 12...19

    /// The digits in `raw` as 0–9, whichever script they were typed in.
    static func digits(in raw: String) -> String {
        raw.compactMap(\.wholeNumberValue)
            .filter { (0...9).contains($0) }
            .map(String.init)
            .joined()
    }

    /// Spaces a number the way it is printed on the card.
    static func grouped(_ digits: String) -> String {
        let sizes: [Int] = switch WalletLeakNetwork.detect(digits) {
        case .amex: [4, 6, 5]
        case .diners: [4, 6, 4]
        default: []
        }
        var groups: [Substring] = []
        var rest = digits[...]
        while !rest.isEmpty {
            let size = groups.count < sizes.count ? sizes[groups.count] : 4
            groups.append(rest.prefix(size))
            rest = rest.dropFirst(size)
        }
        return groups.joined(separator: " ")
    }

    static func isValidLength(_ digits: String) -> Bool {
        lengths.contains(digits.count) && isDigits(digits)
    }

    static func isCVV(_ text: String) -> Bool {
        (3...4).contains(text.count) && isDigits(text)
    }

    /// The Luhn check, which catches one wrong digit and most swapped pairs.
    static func passesCheck(_ digits: String) -> Bool {
        let sum = digits.reversed().compactMap(\.wholeNumberValue).enumerated().reduce(0) { sum, item in
            let value = item.offset.isMultiple(of: 2) ? item.element : item.element * 2
            return sum + (value > 9 ? value - 9 : value)
        }
        return sum.isMultiple(of: 10)
    }

    private static func isDigits(_ text: String) -> Bool {
        text.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
    }
}

enum WalletLeakExpiry {
    /// Shapes what has been typed so far into `MM/YY`. AutoFill can give a full year.
    static func format(_ raw: String) -> String {
        let digits = WalletLeakNumber.digits(in: raw)
        let short = digits.count == 6 ? digits.prefix(2) + digits.suffix(2) : digits.prefix(4)
        return short.count > 2 ? "\(short.prefix(2))/\(short.dropFirst(2))" : String(short)
    }

    static func isValid(_ text: String) -> Bool {
        let digits = WalletLeakNumber.digits(in: text)
        guard digits.count == 4, text == format(digits), let month = Int(digits.prefix(2)) else { return false }
        return (1...12).contains(month)
    }
}

enum WalletLeakError: LocalizedError, Equatable, Sendable {
    /// The user backed out of Face ID. Nothing to report.
    case cancelled
    case locked
    case faceIDFailed
    case faceIDLockedOut
    case faceIDNotSetUp
    case faceIDUnavailable
    case keyMissing
    case keychain(Int32)
    case encryptionFailed
    case cardNotFound
    case cardDamaged(String)
    case bankMissing
    case invalidNumber
    case invalidExpiry
    case invalidCVV
    case passwordTooShort
    case passwordsDiffer
    case wrongPassword
    case notABackup
    case newerBackup

    var errorDescription: String? {
        switch self {
        case .cancelled:
            String(localized: "Face ID was cancelled.")
        case .locked:
            String(localized: "Wallet Leak is locked. Unlock it and try again.")
        case .faceIDFailed:
            String(localized: "Face ID didn't recognise you.")
        case .faceIDLockedOut:
            String(localized: "Face ID is off after too many tries. Lock your iPhone, unlock it with your passcode, then try again.")
        case .faceIDNotSetUp:
            String(localized: "Wallet Leak only opens with Face ID. Set it up in the iPhone's Settings first.")
        case .faceIDUnavailable:
            String(localized: "Orchard can't use Face ID. Allow it in the iPhone's Settings, under Orchard.")
        case .keyMissing:
            String(localized: "The key to these cards is no longer on this iPhone, so they can't be opened.")
        case .keychain(let status):
            String(localized: "The iPhone's Keychain gave an error (\(String(status))). Try again.")
        case .encryptionFailed:
            String(localized: "Encryption failed, so nothing was saved. Try again.")
        case .cardNotFound:
            String(localized: "That card has already been deleted.")
        case .cardDamaged(let name):
            String(localized: "The saved details of \(name) are damaged. Delete the card and add it again.")
        case .bankMissing:
            String(localized: "Enter the bank or a name for the card.")
        case .invalidNumber:
            String(localized: "Enter the whole card number, 12 to 19 digits.")
        case .invalidExpiry:
            String(localized: "Enter the expiry as month and year, such as 08/29.")
        case .invalidCVV:
            String(localized: "The CVV is 3 or 4 digits.")
        case .passwordTooShort:
            String(localized: "Use at least \(WalletLeakBackup.minimumPasswordLength) characters.")
        case .passwordsDiffer:
            String(localized: "The two passwords don't match.")
        case .wrongPassword:
            String(localized: "That password doesn't open this backup, or the file is damaged. Nothing was imported.")
        case .notABackup:
            String(localized: "That file isn't a Wallet Leak backup, or it is damaged. Nothing was imported.")
        case .newerBackup:
            String(localized: "That backup is from a newer version of Orchard. Update Orchard, then import it.")
        }
    }
}
