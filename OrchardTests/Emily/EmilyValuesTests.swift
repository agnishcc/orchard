import XCTest
@testable import Orchard

final class EmilyValuesTests: XCTestCase {
    func testAmountsUseIndianGrouping() {
        XCTAssertEqual(EmilyMoney.format(0), "₹0")
        XCTAssertEqual(EmilyMoney.format(5), "₹0.05")
        XCTAssertEqual(EmilyMoney.format(99_900), "₹999")
        XCTAssertEqual(EmilyMoney.format(12_345_678_950), "₹12,34,56,789.50")
        XCTAssertEqual(EmilyMoney.format(-150_050), "-₹1,500.50")
    }

    func testCompactAmounts() {
        XCTAssertEqual(EmilyMoney.compact(95_000), "₹950")
        XCTAssertEqual(EmilyMoney.compact(150_000), "₹1.5k")
        XCTAssertEqual(EmilyMoney.compact(12_000_000), "₹1.2L")
        XCTAssertEqual(EmilyMoney.compact(2_000_000_000), "₹2Cr")
    }

    func testParsingAmounts() {
        XCTAssertEqual(EmilyMoney.parse("1000.5", decimalSeparator: "."), 100_050)
        XCTAssertEqual(EmilyMoney.parse(" ₹1,24,500.25 ", decimalSeparator: "."), 12_450_025)
        XCTAssertEqual(EmilyMoney.parse(".5", decimalSeparator: "."), 50)
        XCTAssertEqual(EmilyMoney.parse("6658,50", decimalSeparator: ","), 665_850)
        // Floating point would give 1998.
        XCTAssertEqual(EmilyMoney.parse("19.99", decimalSeparator: "."), 1_999)
        XCTAssertEqual(EmilyMoney.parse("1000000000", decimalSeparator: "."), EmilyMoney.maxPaise)
    }

    func testRejectsAmountsItCannotKeepExactly() {
        for text in ["", ".", "0", "-5", "1.234", "1.2.3", "12a", "6,5", "1000000000.01", "99999999999999999999"] {
            XCTAssertNil(EmilyMoney.parse(text, decimalSeparator: "."), text)
        }
        XCTAssertEqual(EmilyMoney.parseFee("0", decimalSeparator: "."), 0)
    }

    func testRatesAreBasisPoints() {
        XCTAssertEqual(EmilyMoney.parseRate("15.99", decimalSeparator: "."), 1_599)
        XCTAssertEqual(EmilyMoney.parseRate("100", decimalSeparator: "."), 10_000)
        XCTAssertNil(EmilyMoney.parseRate("100.01", decimalSeparator: "."))
    }

    func testEditableTextReadsBackTheSame() {
        for paise: Int64 in [1, 50, 100, 100_050, 99_999_999] {
            let text = EmilyMoney.editable(paise, decimalSeparator: ".")
            XCTAssertEqual(EmilyMoney.parse(text, decimalSeparator: "."), paise)
        }
    }

    func testMonths() throws {
        let month = try XCTUnwrap(EmilyMonth(rawValue: "2030-12"))
        XCTAssertEqual(month.rawValue, "2030-12")
        XCTAssertLessThan(month, try XCTUnwrap(EmilyMonth(year: 2031, month: 1)))
        XCTAssertEqual(EmilyMonth(day: "2030-12-31"), month)
        for text in ["2030-13", "2030-1", "1969-12", "2030", "2030-12-01", ""] {
            XCTAssertNil(EmilyMonth(rawValue: text), text)
        }
    }

    func testServerTodayIsTheDayInIndia() throws {
        // 20:00 UTC is already the next day there.
        let evening = try XCTUnwrap(EmilyDay.instant("2030-01-01T20:00:00Z"))
        XCTAssertEqual(EmilyDay.serverToday(now: evening), "2030-01-02")
    }

    func testPickedDayKeepsItsDate() throws {
        for identifier in ["Pacific/Kiritimati", "America/Los_Angeles", "Asia/Kolkata"] {
            let zone = try XCTUnwrap(TimeZone(identifier: identifier))
            let date = try XCTUnwrap(EmilyDay.date(from: "2030-03-09", timeZone: zone))
            XCTAssertEqual(EmilyDay.string(from: date, timeZone: zone), "2030-03-09")
        }
    }

    func testTimestampsWithLongFractions() {
        XCTAssertEqual(
            EmilyDay.instant("2030-01-01T10:20:30.123456789Z"),
            EmilyDay.instant("2030-01-01T10:20:30Z")
        )
        XCTAssertNotNil(EmilyDay.instant("2030-01-01T10:20:30.123456Z"))
        XCTAssertNil(EmilyDay.instant("yesterday"))
    }

    func testAddresses() {
        XCTAssertEqual(EmilyAddress.parse("emily.example.com")?.absoluteString, "https://emily.example.com")
        XCTAssertEqual(EmilyAddress.parse(" HTTP://emily.example.com:8080/ ")?.absoluteString, "http://emily.example.com:8080")
        XCTAssertNil(EmilyAddress.parse("ftp://emily.example.com"))
        XCTAssertNil(EmilyAddress.parse(""))
    }
}
