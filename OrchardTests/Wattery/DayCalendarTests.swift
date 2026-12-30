import XCTest
@testable import Orchard

final class DayCalendarTests: XCTestCase {
    private func nyCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int = 0,
        second: Int = 0,
        timeZone: TimeZone
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        )!
    }

    func testDayStartHourClamping() {
        XCTAssertEqual(DayCalendar(dayStartHour: -3).dayStartHour, 0)
        XCTAssertEqual(DayCalendar(dayStartHour: 4).dayStartHour, 4)
        XCTAssertEqual(DayCalendar(dayStartHour: 12).dayStartHour, 6)
    }

    func testDayStartOffsetFourAM() {
        let cal = nyCalendar()
        let tz = cal.timeZone
        let dayCal = DayCalendar(dayStartHour: 4, calendar: cal)

        let beforeBoundary = date(year: 2026, month: 5, day: 10, hour: 3, minute: 59, second: 59, timeZone: tz)
        let atBoundary = date(year: 2026, month: 5, day: 10, hour: 4, minute: 0, second: 0, timeZone: tz)

        XCTAssertEqual(dayCal.day(for: beforeBoundary), HydrationDay(year: 2026, month: 5, day: 9))
        XCTAssertEqual(dayCal.day(for: atBoundary), HydrationDay(year: 2026, month: 5, day: 10))
    }

    func testSpringForwardDSTWithVariousDayStartHours() {
        // 2026-03-08 in America/New_York: 01:59:59 EST -> 03:00:00 EDT (2 AM skipped)
        let cal = nyCalendar()
        let tz = cal.timeZone

        // Midnight start: 23-hour day
        let midnightCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let march8 = HydrationDay(year: 2026, month: 3, day: 8)
        XCTAssertEqual(midnightCal.interval(for: march8).duration, 23 * 3600, accuracy: 0.001)

        // 4 AM start: 03:30 EDT is still March 7; 04:00 EDT & 04:30 EDT are March 8
        let fourAMCal = DayCalendar(dayStartHour: 4, calendar: cal)
        let justBefore4AM = date(year: 2026, month: 3, day: 8, hour: 3, minute: 30, timeZone: tz)
        let at4AM = date(year: 2026, month: 3, day: 8, hour: 4, minute: 0, timeZone: tz)
        let after4AM = date(year: 2026, month: 3, day: 8, hour: 4, minute: 30, timeZone: tz)
        XCTAssertEqual(fourAMCal.day(for: justBefore4AM), HydrationDay(year: 2026, month: 3, day: 7))
        XCTAssertEqual(fourAMCal.day(for: at4AM), march8)
        XCTAssertEqual(fourAMCal.day(for: after4AM), march8)

        // 2 AM start (skipped hour): March 8 starts at 03:00 EDT and lasts 23h; March 7 lasts 24h
        let twoAMCal = DayCalendar(dayStartHour: 2, calendar: cal)
        let march7 = HydrationDay(year: 2026, month: 3, day: 7)
        let march7Interval = twoAMCal.interval(for: march7)
        let march8Interval = twoAMCal.interval(for: march8)
        XCTAssertEqual(march7Interval.duration, 24 * 3600, accuracy: 0.001)
        XCTAssertEqual(march8Interval.duration, 23 * 3600, accuracy: 0.001)
        XCTAssertEqual(march7Interval.end, march8Interval.start)

        let justBeforeJump = date(year: 2026, month: 3, day: 8, hour: 1, minute: 59, second: 59, timeZone: tz)
        let rightAfterJump = justBeforeJump.addingTimeInterval(1)
        XCTAssertEqual(twoAMCal.day(for: justBeforeJump), march7)
        XCTAssertEqual(twoAMCal.day(for: rightAfterJump), march8)
    }

    func testFallBackDSTWithVariousDayStartHours() {
        // 2026-11-01 in America/New_York: 01:00–01:59 repeats
        let cal = nyCalendar()
        let tz = cal.timeZone

        // Midnight start: 25-hour day
        let midnightCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let nov1 = HydrationDay(year: 2026, month: 11, day: 1)
        XCTAssertEqual(midnightCal.interval(for: nov1).duration, 25 * 3600, accuracy: 0.001)

        // 4 AM start: both 01:30 EDT and 01:30 EST and 03:30 EST belong to Oct 31; 04:00 EST belongs to Nov 1
        let fourAMCal = DayCalendar(dayStartHour: 4, calendar: cal)
        let oct31 = HydrationDay(year: 2026, month: 10, day: 31)
        let oct31Interval = fourAMCal.interval(for: oct31)
        XCTAssertEqual(oct31Interval.duration, 25 * 3600, accuracy: 0.001)

        let first130 = oct31Interval.start.addingTimeInterval(21.5 * 3600) // 01:30 EDT
        let second130 = first130.addingTimeInterval(3600) // 01:30 EST
        let at330EST = date(year: 2026, month: 11, day: 1, hour: 3, minute: 30, timeZone: tz)
        let at400EST = date(year: 2026, month: 11, day: 1, hour: 4, minute: 0, timeZone: tz)
        XCTAssertEqual(fourAMCal.day(for: first130), oct31)
        XCTAssertEqual(fourAMCal.day(for: second130), oct31)
        XCTAssertEqual(fourAMCal.day(for: at330EST), oct31)
        XCTAssertEqual(fourAMCal.day(for: at400EST), nov1)

        // 1 AM start (repeated hour): Nov 1 starts at first 01:00 EDT (25h day)
        let oneAMCal = DayCalendar(dayStartHour: 1, calendar: cal)
        let nov1Interval = oneAMCal.interval(for: nov1)
        XCTAssertEqual(nov1Interval.duration, 25 * 3600, accuracy: 0.001)
        XCTAssertEqual(oneAMCal.day(for: nov1Interval.start.addingTimeInterval(-1)), oct31)
        XCTAssertEqual(oneAMCal.day(for: nov1Interval.start), nov1)
        XCTAssertEqual(oneAMCal.day(for: nov1Interval.start.addingTimeInterval(1800)), nov1)
        XCTAssertEqual(oneAMCal.day(for: nov1Interval.start.addingTimeInterval(5400)), nov1)
    }

    func testTimeZoneChangeAndDaysInInterval() {
        var laCal = Calendar(identifier: .gregorian)
        laCal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        var tokyoCal = Calendar(identifier: .gregorian)
        tokyoCal.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        // 2026-06-01 23:00 PDT = 2026-06-02 15:00 JST
        let instant = date(year: 2026, month: 6, day: 1, hour: 23, timeZone: laCal.timeZone)
        let laDay = DayCalendar(dayStartHour: 0, calendar: laCal).day(for: instant)
        let tokyoDay = DayCalendar(dayStartHour: 0, calendar: tokyoCal).day(for: instant)

        XCTAssertEqual(laDay, HydrationDay(year: 2026, month: 6, day: 1))
        XCTAssertEqual(tokyoDay, HydrationDay(year: 2026, month: 6, day: 2))

        let dayCal = DayCalendar(dayStartHour: 4, calendar: laCal)
        let d1 = HydrationDay(year: 2026, month: 6, day: 1)
        let d2 = HydrationDay(year: 2026, month: 6, day: 2)
        let d3 = HydrationDay(year: 2026, month: 6, day: 3)

        // Single-day interval returns only that day (not nextDay at boundary)
        XCTAssertEqual(dayCal.days(in: dayCal.interval(for: d1)), [d1])

        // Multi-day interval
        let multi = DateInterval(start: dayCal.interval(for: d1).start, end: dayCal.interval(for: d3).end)
        XCTAssertEqual(dayCal.days(in: multi), [d1, d2, d3])

        // Zero-duration interval
        let zero = DateInterval(start: dayCal.interval(for: d2).start, duration: 0)
        XCTAssertEqual(dayCal.days(in: zero), [d2])
    }
}
