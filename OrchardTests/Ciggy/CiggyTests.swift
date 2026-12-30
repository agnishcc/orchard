import Foundation
import XCTest
@testable import Orchard

@MainActor
final class CiggyTests: XCTestCase {
    private func withStore(_ body: (CiggyStore, URL) throws -> Void) rethrows {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ciggy-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(CiggyStore(directory: directory), directory)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        calendar.firstWeekday = 2
        return calendar
    }

    /// Wednesday 10 June 2026 is the 10th, so its week starts on Monday the 8th.
    private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0, month: Int = 6) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func entry(_ date: Date, price: Int64? = nil) -> CiggyEntry {
        CiggyEntry(smokedAt: date, pricePaise: price, source: .app)
    }

    // MARK: - Prices

    func testPriceChangeLeavesEarlierEntriesAlone() throws {
        try withStore { store, directory in
            try store.log(source: .app, at: date(8))
            try store.setPrice(1_800)
            try store.log(source: .shortcut, at: date(9))
            try store.setPrice(2_000)
            try store.log(source: .app, at: date(10))

            XCTAssertEqual(store.entries.map(\.pricePaise), [2_000, 1_800, nil])
            XCTAssertEqual(CiggyStats(entries: store.entries, now: date(10), calendar: calendar).thisWeek.spentPaise, 3_800)

            let relaunched = CiggyStore(directory: directory)
            XCTAssertEqual(relaunched.entries, store.entries)
            XCTAssertEqual(relaunched.pricePaise, 2_000)
        }
    }

    func testEditingOneEntryChangesOnlyThatEntry() throws {
        try withStore { store, _ in
            try store.setPrice(1_800)
            let first = try store.log(source: .app, at: date(9))
            let second = try store.log(source: .app, at: date(10))
            try store.update(id: first.id, smokedAt: date(7), pricePaise: 2_500)

            XCTAssertEqual(store.entries.map(\.id), [second.id, first.id])
            XCTAssertEqual(store.entries.map(\.pricePaise), [1_800, 2_500])
            XCTAssertEqual(store.entries.last?.smokedAt, date(7))
            XCTAssertEqual(store.pricePaise, 1_800)

            try store.delete(id: first.id)
            XCTAssertEqual(store.entries.map(\.id), [second.id])
            XCTAssertThrowsError(try store.update(id: first.id, smokedAt: date(7), pricePaise: nil)) {
                XCTAssertEqual($0 as? CiggyError, .entryNotFound)
            }
        }
    }

    func testPriceField() throws {
        XCTAssertNil(try CiggyPrice.parse("  "))
        XCTAssertEqual(try CiggyPrice.parse("18.5", decimalSeparator: "."), 1_850)
        XCTAssertEqual(try CiggyPrice.parse("0", decimalSeparator: "."), 0)
        for bad in ["abc", "-5", "10001"] {
            XCTAssertThrowsError(try CiggyPrice.parse(bad, decimalSeparator: "."))
        }
    }

    // MARK: - Backups

    func testBackupRestoresEverythingOnce() throws {
        try withStore { store, _ in
            try store.setPrice(1_800)
            try store.log(source: .shortcut, at: Date(timeIntervalSince1970: 1_780_000_000.75))
            try store.log(source: .app, at: date(10))
            let backup = try store.exportBackup()

            try withStore { other, _ in
                XCTAssertEqual(try other.importBackup(backup), CiggyImportSummary(added: 2, alreadyHere: 0))
                XCTAssertEqual(other.entries, store.entries)
                XCTAssertEqual(other.pricePaise, 1_800)
                XCTAssertEqual(try other.importBackup(backup), CiggyImportSummary(added: 0, alreadyHere: 2))
                XCTAssertEqual(other.entries.count, 2)
            }
        }
    }

    func testImportKeepsLocalEditsAndPrice() throws {
        try withStore { store, _ in
            try store.setPrice(1_800)
            let logged = try store.log(source: .app, at: date(10))
            let backup = try store.exportBackup()
            try store.update(id: logged.id, smokedAt: date(10), pricePaise: 2_200)
            try store.setPrice(2_000)
            _ = try store.importBackup(backup)

            XCTAssertEqual(store.entries.map(\.pricePaise), [2_200])
            XCTAssertEqual(store.pricePaise, 2_000)
        }
    }

    func testImportRefusesOtherFiles() throws {
        try withStore { store, _ in
            try store.log(source: .app, at: date(10))
            let cases: [(String, CiggyError)] = [
                ("not json", .notABackup),
                (#"{"entries":[]}"#, .notABackup),
                (#"{"format":"orchard.ciggy","version":1,"entries":[{"id":"x"}]}"#, .notABackup),
                (#"{"format":"orchard.ciggy","version":1,"pricePaise":-1,"entries":[]}"#, .notABackup),
                (#"{"format":"orchard.ciggy","version":2,"entries":"new"}"#, .newerBackup),
            ]
            for (text, expected) in cases {
                XCTAssertThrowsError(try store.importBackup(Data(text.utf8)), text) {
                    XCTAssertEqual($0 as? CiggyError, expected, text)
                }
            }
            XCTAssertEqual(store.entries.count, 1)
        }
    }

    func testDamagedFileIsNeverOverwritten() throws {
        try withStore { _, directory in
            let file = directory.appendingPathComponent("cigarettes.json")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("damaged".utf8).write(to: file)

            let store = CiggyStore(directory: directory)
            XCTAssertEqual(store.storageError, .corrupt)
            XCTAssertThrowsError(try store.log(source: .app))
            XCTAssertThrowsError(try LogCigaretteIntent.execute(store: store))
            XCTAssertEqual(try Data(contentsOf: file), Data("damaged".utf8))

            try store.setAsideDamagedFile()
            XCTAssertNil(store.storageError)
            try store.log(source: .app)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2)
        }
    }

    // MARK: - Stats

    func testStatsByDayAndWeek() {
        let now = date(10, 18)
        let stats = CiggyStats(
            entries: [
                entry(date(10, 19)), // still to come, so not counted
                entry(date(10, 18), price: 2_000),
                entry(date(10, 0), price: 1_800),
                entry(date(9, 23, 59)),
                entry(date(8, 0)),
                entry(date(7, 23, 59)),
                entry(date(1)),
                entry(date(31, month: 5)),
            ],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(stats.today.count, 2)
        XCTAssertEqual(stats.today.spentPaise, 3_800)
        XCTAssertEqual(stats.yesterday.count, 1)
        XCTAssertEqual(stats.thisWeek.count, 4)
        XCTAssertEqual(stats.lastWeek.count, 2)
        XCTAssertEqual(stats.weeks[5].count, 1)
        XCTAssertEqual(stats.lastSmokedAt, now)
        XCTAssertEqual(stats.days.map(\.count), [0, 0, 0, 1, 1, 1, 2])
        XCTAssertEqual(stats.weeks.count, 8)
        XCTAssertEqual(stats.dailyAverage ?? 0, 3.0 / 7, accuracy: 0.0001)
    }

    func testAverageStartsWithTheFirstDay() {
        let first = [entry(date(10, 9)), entry(date(10, 8))]
        XCTAssertNil(CiggyStats(entries: [], now: date(10), calendar: calendar).dailyAverage)
        XCTAssertNil(CiggyStats(entries: first, now: date(10), calendar: calendar).dailyAverage)
        XCTAssertEqual(CiggyStats(entries: first, now: date(11), calendar: calendar).dailyAverage, 2)
        XCTAssertEqual(CiggyStats(entries: first, now: date(12), calendar: calendar).dailyAverage, 1)
    }

    func testDaysAcrossAClockChange() {
        var newYork = calendar
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        // Clocks go forward on Sunday 8 March 2026.
        let now = newYork.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
        let entries = (4...10).map { day in
            entry(newYork.date(from: DateComponents(year: 2026, month: 3, day: day, hour: 0, minute: 30))!)
        }
        let stats = CiggyStats(entries: entries, now: now, calendar: newYork)
        XCTAssertEqual(stats.days.map(\.count), Array(repeating: 1, count: 7))
        XCTAssertEqual(stats.thisWeek.count, 2)
        XCTAssertEqual(stats.lastWeek.count, 5)
    }

    func testActivitySections() {
        let sections = CiggyDaySection.sections(
            for: [entry(date(10, 9), price: 1_800), entry(date(10, 8)), entry(date(9, 22))],
            calendar: calendar
        )
        XCTAssertEqual(sections.map { $0.rows.count }, [2, 1])
        XCTAssertEqual(sections[0].spentPaise, 1_800)
        XCTAssertEqual(sections.flatMap(\.rows).map(\.gap), [3_600, 36_000, nil])
    }

    func testDurations() {
        XCTAssertEqual(ShortDuration.format(59), "under 1m")
        XCTAssertEqual(ShortDuration.format(45 * 60), "45m")
        XCTAssertEqual(ShortDuration.format(130 * 60), "2h 10m")
        XCTAssertEqual(ShortDuration.format(76 * 3_600), "3d 4h")
    }

    // MARK: - Shortcut

    func testShortcutLogsOne() throws {
        try withStore { store, _ in
            try store.setPrice(1_800)
            XCTAssertEqual(
                try LogCigaretteIntent.execute(store: store, now: date(10, 9), calendar: calendar),
                "Logged. 1 today."
            )
            XCTAssertEqual(
                try LogCigaretteIntent.execute(store: store, now: date(10, 11, 10), calendar: calendar),
                "Logged. 2 today. 2h 10m since the last one."
            )
            XCTAssertEqual(store.entries.count, 2)
            XCTAssertTrue(store.entries.allSatisfy { $0.source == .shortcut && $0.pricePaise == 1_800 })
        }
    }
}
