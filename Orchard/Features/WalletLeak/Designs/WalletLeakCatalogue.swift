import Foundation

/// The banks, networks and card designs an Emily server offers.
struct WalletLeakCatalogue: Codable, Equatable, Sendable {
    /// An SVG on the server. The hash changes whenever its contents do.
    struct File: Codable, Hashable, Sendable {
        let path: String
        let sha256: String
    }

    struct Bank: Codable, Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        /// For light backgrounds.
        let logo: File
        /// For dark backgrounds.
        let logoDark: File
        /// First digits of the bank's card numbers.
        let prefixes: [String]
    }

    struct Network: Codable, Identifiable, Equatable, Sendable {
        /// Matches `WalletLeakNetwork.rawValue` for the networks Orchard knows.
        let id: String
        let logo: File
        let logoDark: File
    }

    struct Design: Codable, Identifiable, Equatable, Sendable {
        let id: String
        let bankId: String
        let name: String
        /// `light` or `dark`: the colour of text that stands out on the background.
        let ink: String
        /// Has no logos of the bank or network.
        let background: File

        var usesDarkInk: Bool { ink == "dark" }
    }

    let banks: [Bank]
    let networks: [Network]
    let cards: [Design]

    var files: Set<File> {
        Set(
            banks.flatMap { [$0.logo, $0.logoDark] }
                + networks.flatMap { [$0.logo, $0.logoDark] }
                + cards.map(\.background)
        )
    }

    // MARK: - Lookup

    func bank(_ id: String?) -> Bank? {
        banks.first { $0.id == id }
    }

    func designs(ofBank id: String?) -> [Design] {
        cards.filter { $0.bankId == id }
    }

    /// The design with this ID, as long as it belongs to the bank.
    func design(_ id: String?, ofBank bankID: String?) -> Design? {
        cards.first { $0.id == id && $0.bankId == bankID }
    }

    /// The bank a number belongs to, judged by its longest matching prefix. The list isn't
    /// official and co-branded cards carry their partner's numbers, so it can be wrong.
    func bank(forNumber digits: String) -> Bank? {
        var best: (bank: Bank, length: Int)?
        for bank in banks {
            for prefix in bank.prefixes where prefix.count > best?.length ?? 0 && digits.hasPrefix(prefix) {
                best = (bank, prefix.count)
            }
        }
        return best?.bank
    }

    // MARK: - Matching typed names

    /// The bank a typed name means, if only one fits. The number decides between several.
    func bank(named name: String, number digits: String) -> Bank? {
        let fits = banks.filter { Self.isSameName(name, $0.name) }
        if let expected = bank(forNumber: digits), fits.contains(expected) { return expected }
        return fits.count == 1 ? fits[0] : nil
    }

    /// The bank's design a typed card name means, if only one fits.
    func design(named name: String, ofBank bankID: String) -> Design? {
        let fits = designs(ofBank: bankID).filter { Self.isSameName(name, $0.name) }
        return fits.count == 1 ? fits[0] : nil
    }

    /// True when one name holds the other, such as Infinia and Infinia Metal.
    static func isSameName(_ first: String, _ second: String) -> Bool {
        let (a, b) = (letters(first), letters(second))
        guard min(a.count, b.count) >= 3 else { return false }
        return a.contains(b) || b.contains(a)
    }

    private static func letters(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}

/// The downloaded pictures that make up one card's face.
struct WalletLeakArtwork: Equatable, Sendable {
    var design: WalletLeakCatalogue.Design?
    var bankLogo: WalletLeakCatalogue.File?
    var networkLogo: WalletLeakCatalogue.File?

    var usesDarkInk: Bool { design?.usesDarkInk ?? false }

    var files: [WalletLeakCatalogue.File] {
        [design?.background, bankLogo, networkLogo].compactMap { $0 }
    }
}

extension WalletLeakCatalogue {
    func artwork(bankID: String?, designID: String?, network: WalletLeakNetwork) -> WalletLeakArtwork {
        let design = design(designID, ofBank: bankID)
        let isLight = design?.usesDarkInk ?? false
        let bank = bank(bankID)
        let network = networks.first { $0.id == network.rawValue }
        return WalletLeakArtwork(
            design: design,
            bankLogo: isLight ? bank?.logo : bank?.logoDark,
            networkLogo: isLight ? network?.logo : network?.logoDark
        )
    }
}
