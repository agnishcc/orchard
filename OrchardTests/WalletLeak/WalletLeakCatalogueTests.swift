import Foundation
import XCTest
@testable import Orchard

/// Made-up banks and prefixes.
final class WalletLeakCatalogueTests: XCTestCase {
    private typealias File = WalletLeakCatalogue.File

    private static func file(_ path: String) -> File {
        File(path: path, sha256: path)
    }

    private static func bank(_ id: String, _ name: String, _ prefixes: [String]) -> WalletLeakCatalogue.Bank {
        .init(
            id: id, name: name, logo: file("banks/\(id).svg"), logoDark: file("banks/\(id)-dark.svg"),
            prefixes: prefixes
        )
    }

    private static func design(_ id: String, _ bank: String, _ name: String, ink: String = "light") -> WalletLeakCatalogue.Design {
        .init(id: id, bankId: bank, name: name, ink: ink, background: file("cards/\(id).svg"))
    }

    private let catalogue = WalletLeakCatalogue(
        banks: [
            bank("north", "North Bank", ["411111", "52"]),
            bank("south", "South Bank", ["41111122", "521"]),
            bank("south-east", "South East", []),
        ],
        networks: [.init(id: "visa", logo: file("networks/visa.svg"), logoDark: file("networks/visa-dark.svg"))],
        cards: [
            design("north-gold", "north", "Gold Metal"),
            design("north-play-red", "north", "Play Red", ink: "dark"),
            design("north-play-blue", "north", "Play Blue"),
            design("south-gold", "south", "Gold"),
        ]
    )

    func testBankComesFromTheLongestPrefix() {
        let cases: [(String, String?)] = [
            ("4111111111111111", "north"),
            ("4111112211111111", "south"),
            ("411111", "north"),
            ("41111", nil),
            ("5200000000000000", "north"),
            ("5210000000000000", "south"),
            ("", nil),
        ]
        for (number, bank) in cases {
            XCTAssertEqual(catalogue.bank(forNumber: number)?.id, bank, number)
        }
    }

    func testTypedNamesFindTheirBankAndDesign() {
        XCTAssertEqual(catalogue.bank(named: "north", number: "")?.id, "north")
        XCTAssertEqual(catalogue.bank(named: "NORTH BANK Ltd", number: "")?.id, "north")
        XCTAssertNil(catalogue.bank(named: "bank", number: ""))
        XCTAssertEqual(catalogue.bank(named: "bank", number: "5210000000000000")?.id, "south")
        XCTAssertNil(catalogue.bank(named: "West", number: "5210000000000000"))
        XCTAssertNil(catalogue.bank(named: "", number: "5210000000000000"))

        XCTAssertEqual(catalogue.design(named: "gold", ofBank: "north")?.id, "north-gold")
        XCTAssertEqual(catalogue.design(named: "Gold", ofBank: "south")?.id, "south-gold")
        XCTAssertNil(catalogue.design(named: "Play", ofBank: "north"), "Two designs fit")
        XCTAssertNil(catalogue.design(named: "", ofBank: "north"))
    }

    func testDesignCountsOnlyForItsOwnBank() {
        XCTAssertEqual(catalogue.design("north-gold", ofBank: "north")?.name, "Gold Metal")
        XCTAssertNil(catalogue.design("north-gold", ofBank: "south"))
        XCTAssertNil(catalogue.design("north-gold", ofBank: nil))
        XCTAssertNil(catalogue.design(nil, ofBank: "north"))
        XCTAssertEqual(catalogue.designs(ofBank: "south").map(\.id), ["south-gold"])
        XCTAssertTrue(catalogue.designs(ofBank: nil).isEmpty)
    }

    func testLogosMatchTheBackground() {
        let onDark = catalogue.artwork(bankID: "north", designID: "north-gold", network: .visa)
        XCTAssertEqual(onDark.files.map(\.path), ["cards/north-gold.svg", "banks/north-dark.svg", "networks/visa-dark.svg"])

        let onLight = catalogue.artwork(bankID: "north", designID: "north-play-red", network: .visa)
        XCTAssertEqual(onLight.files.map(\.path), ["cards/north-play-red.svg", "banks/north.svg", "networks/visa.svg"])

        // The colours are all dark.
        let plain = catalogue.artwork(bankID: "north", designID: nil, network: .rupay)
        XCTAssertEqual(plain.files.map(\.path), ["banks/north-dark.svg"])

        let gone = catalogue.artwork(bankID: "removed", designID: "removed-card", network: .other)
        XCTAssertTrue(gone.files.isEmpty)
    }
}
