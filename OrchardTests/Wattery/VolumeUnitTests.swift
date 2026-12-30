import XCTest
@testable import Orchard

final class VolumeUnitTests: XCTestCase {
    private let usLocale = Locale(identifier: "en_US")
    private let deLocale = Locale(identifier: "de_DE")

    func testMillilitersToFluidOuncesConversion() {
        XCTAssertEqual(VolumeUnit.ml.convert(milliliters: 250), 250, accuracy: 0.0001)
        XCTAssertEqual(VolumeUnit.flOz.convert(milliliters: 29.5735), 1.0, accuracy: 0.0001)
        XCTAssertEqual(VolumeUnit.flOz.convert(milliliters: 250), 250.0 / 29.5735, accuracy: 0.0001)
        XCTAssertEqual(VolumeUnit.flOz.toMilliliters(8.5), 251)
        XCTAssertEqual(VolumeUnit.ml.toMilliliters(250.6), 251)
    }

    func testDisplayRoundingAndFormatting() {
        XCTAssertEqual(VolumeUnit.ml.format(milliliters: 250, locale: usLocale), "250 ml")
        XCTAssertEqual(VolumeUnit.ml.format(milliliters: 2000, locale: usLocale), "2000 ml")

        // 250 ml = 8.4535 fl oz -> rounds to nearest 0.5 -> 8.5 fl oz
        XCTAssertEqual(VolumeUnit.flOz.displayValue(fromMilliliters: 250), 8.5, accuracy: 0.0001)
        XCTAssertEqual(VolumeUnit.flOz.format(milliliters: 250, locale: usLocale), "8.5 fl oz")

        // 237 ml = 8.0139 fl oz -> rounds to 8.0 -> drops .0 cleanly
        XCTAssertEqual(VolumeUnit.flOz.displayValue(fromMilliliters: 237), 8.0, accuracy: 0.0001)
        XCTAssertEqual(VolumeUnit.flOz.format(milliliters: 237, locale: usLocale), "8 fl oz")

        // 500 ml = 16.907 fl oz -> rounds to 17.0 -> drops .0 cleanly
        XCTAssertEqual(VolumeUnit.flOz.format(milliliters: 500, locale: usLocale), "17 fl oz")

        // Locale decimal separator formatting
        XCTAssertEqual(VolumeUnit.flOz.format(milliliters: 250, locale: deLocale), "8,5 fl oz")
    }

    func testParsingValidInputs() {
        XCTAssertEqual(VolumeUnit.ml.parseToMilliliters("250", locale: usLocale), 250)
        XCTAssertEqual(VolumeUnit.ml.parseToMilliliters("  350 \n", locale: usLocale), 350)
        XCTAssertEqual(VolumeUnit.ml.parseToMilliliters("1,500", locale: usLocale), 1500)
        XCTAssertEqual(VolumeUnit.ml.parseToMilliliters("250.4", locale: usLocale), 250)
        XCTAssertEqual(VolumeUnit.ml.parseToMilliliters("250,6", locale: deLocale), 251)

        XCTAssertEqual(VolumeUnit.flOz.parseToMilliliters("8.5", locale: usLocale), 251)
        XCTAssertEqual(VolumeUnit.flOz.parseToMilliliters("8,5", locale: usLocale), 251)
        XCTAssertEqual(VolumeUnit.flOz.parseToMilliliters("8,5", locale: deLocale), 251)
        XCTAssertEqual(VolumeUnit.flOz.parseToMilliliters("8.5", locale: deLocale), 251)
        XCTAssertEqual(VolumeUnit.flOz.parseToMilliliters("16", locale: usLocale), 473)
    }

    func testParsingInvalidOrNonPositiveInputsReturnsNil() {
        let invalidInputs = ["", "   ", "0", "0.0", "-100", "-0.5", "abc", "250 ml", "0x10", "NaN", "inf", "12..3"]
        for input in invalidInputs {
            XCTAssertNil(VolumeUnit.ml.parseToMilliliters(input, locale: usLocale), "Expected nil for \(input)")
            XCTAssertNil(VolumeUnit.flOz.parseToMilliliters(input, locale: usLocale), "Expected nil for \(input)")
        }
    }
}
