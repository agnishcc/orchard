import XCTest
@testable import Orchard

final class ReminderPlannerTests: XCTestCase {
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
        calendar: Calendar
    ) -> Date {
        calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        )!
    }

    func testNoDrinksYetStartsAtWindowStartAndFormatsRemaining() {
        let cal = nyCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let now = date(year: 2026, month: 6, day: 10, hour: 7, minute: 30, calendar: cal)

        let planned = ReminderPlanner.plan(
            ReminderPlanInput(
                now: now,
                lastDrinkTimestamp: nil,
                todayTotalML: 0,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 12 * 60,
                intervalMinutes: 90,
                pauseAfterGoal: true,
                dayCalendar: dayCal,
                horizonDays: 2
            )
        )

        // Day 0: 09:00, 10:30, 12:00. Day 1: 09:00, 10:30, 12:00
        XCTAssertEqual(planned.count, 6)
        XCTAssertEqual(planned[0].fireDate, date(year: 2026, month: 6, day: 10, hour: 9, minute: 0, calendar: cal))
        XCTAssertEqual(planned[0].body, "2000 ml to go")
        XCTAssertEqual(planned[1].fireDate, date(year: 2026, month: 6, day: 10, hour: 10, minute: 30, calendar: cal))
        XCTAssertEqual(planned[2].fireDate, date(year: 2026, month: 6, day: 10, hour: 12, minute: 0, calendar: cal))
        XCTAssertEqual(planned[3].fireDate, date(year: 2026, month: 6, day: 11, hour: 9, minute: 0, calendar: cal))
        XCTAssertEqual(planned[3].body, "Time to hydrate")
    }

    func testResetAfterDrinkShiftsScheduleAndAdvancesPastNow() {
        let cal = nyCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)

        // Drank at 10:15, now is 10:15 -> next reminder at 11:45, then 13:15, ..., 19:15, 20:45 (<= 21:00)
        let drinkAt1015 = date(year: 2026, month: 6, day: 10, hour: 10, minute: 15, calendar: cal)
        let plannedAfterDrink = ReminderPlanner.plan(
            ReminderPlanInput(
                now: drinkAt1015,
                lastDrinkTimestamp: drinkAt1015,
                todayTotalML: 1250,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 21 * 60,
                intervalMinutes: 90,
                pauseAfterGoal: true,
                dayCalendar: dayCal,
                horizonDays: 1
            )
        )

        XCTAssertEqual(plannedAfterDrink.first?.fireDate, date(year: 2026, month: 6, day: 10, hour: 11, minute: 45, calendar: cal))
        XCTAssertEqual(plannedAfterDrink.first?.body, "750 ml to go")
        XCTAssertEqual(plannedAfterDrink.last?.fireDate, date(year: 2026, month: 6, day: 10, hour: 20, minute: 45, calendar: cal))

        // If user missed 11:45 and 13:15 and now is 14:00, next reminder should be 14:45
        let now1400 = date(year: 2026, month: 6, day: 10, hour: 14, minute: 0, calendar: cal)
        let plannedMissed = ReminderPlanner.plan(
            ReminderPlanInput(
                now: now1400,
                lastDrinkTimestamp: drinkAt1015,
                todayTotalML: 1250,
                todayTargetML: 2000,
                unit: .flOz,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 21 * 60,
                intervalMinutes: 90,
                pauseAfterGoal: true,
                dayCalendar: dayCal,
                horizonDays: 1
            )
        )

        XCTAssertEqual(plannedMissed.first?.fireDate, date(year: 2026, month: 6, day: 10, hour: 14, minute: 45, calendar: cal))
        XCTAssertEqual(plannedMissed.first?.body, "25.5 fl oz to go")
    }

    func testGoalReachedPauseTrueSkipsTodayPauseFalseContinuesToday() {
        let cal = nyCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let now = date(year: 2026, month: 6, day: 10, hour: 11, minute: 0, calendar: cal)

        let paused = ReminderPlanner.plan(
            ReminderPlanInput(
                now: now,
                lastDrinkTimestamp: now,
                todayTotalML: 2000,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 21 * 60,
                intervalMinutes: 90,
                pauseAfterGoal: true,
                dayCalendar: dayCal,
                horizonDays: 2
            )
        )

        // All of June 10 is skipped; first reminder is June 11 at 09:00
        XCTAssertEqual(paused.first?.fireDate, date(year: 2026, month: 6, day: 11, hour: 9, minute: 0, calendar: cal))
        XCTAssertEqual(paused.first?.body, "Time to hydrate")

        let continued = ReminderPlanner.plan(
            ReminderPlanInput(
                now: now,
                lastDrinkTimestamp: now,
                todayTotalML: 2200,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 21 * 60,
                intervalMinutes: 90,
                pauseAfterGoal: false,
                dayCalendar: dayCal,
                horizonDays: 1
            )
        )

        XCTAssertEqual(continued.first?.fireDate, date(year: 2026, month: 6, day: 10, hour: 12, minute: 30, calendar: cal))
        XCTAssertEqual(continued.first?.body, "Time to hydrate")
    }

    func testWindowEdgesAndInvalidInputs() {
        let cal = nyCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let nowAfterEnd = date(year: 2026, month: 6, day: 10, hour: 21, minute: 1, calendar: cal)

        let afterWindow = ReminderPlanner.plan(
            ReminderPlanInput(
                now: nowAfterEnd,
                lastDrinkTimestamp: nil,
                todayTotalML: 500,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 21 * 60,
                intervalMinutes: 60,
                pauseAfterGoal: true,
                dayCalendar: dayCal,
                horizonDays: 2
            )
        )

        XCTAssertEqual(afterWindow.first?.fireDate, date(year: 2026, month: 6, day: 11, hour: 9, minute: 0, calendar: cal))

        // Early morning drink before window start clamps up to windowStart
        let earlyNow = date(year: 2026, month: 6, day: 10, hour: 7, minute: 0, calendar: cal)
        let earlyDrink = date(year: 2026, month: 6, day: 10, hour: 6, minute: 45, calendar: cal)
        let clampedToStart = ReminderPlanner.plan(
            ReminderPlanInput(
                now: earlyNow,
                lastDrinkTimestamp: earlyDrink,
                todayTotalML: 250,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 10 * 60,
                intervalMinutes: 60,
                pauseAfterGoal: true,
                dayCalendar: dayCal,
                horizonDays: 1
            )
        )
        XCTAssertEqual(clampedToStart.map(\.fireDate), [
            date(year: 2026, month: 6, day: 10, hour: 9, minute: 0, calendar: cal),
            date(year: 2026, month: 6, day: 10, hour: 10, minute: 0, calendar: cal),
        ])

        // Invalid window (end <= start) and invalid interval (<= 0) return empty
        let equalBounds = ReminderPlanner.plan(
            ReminderPlanInput(
                now: earlyNow,
                lastDrinkTimestamp: nil,
                todayTotalML: 0,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 9 * 60,
                intervalMinutes: 60,
                pauseAfterGoal: true,
                dayCalendar: dayCal
            )
        )
        XCTAssertTrue(equalBounds.isEmpty)

        let reversedBounds = ReminderPlanner.plan(
            ReminderPlanInput(
                now: earlyNow,
                lastDrinkTimestamp: nil,
                todayTotalML: 0,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 21 * 60,
                windowEndMinutes: 9 * 60,
                intervalMinutes: 60,
                pauseAfterGoal: true,
                dayCalendar: dayCal
            )
        )
        XCTAssertTrue(reversedBounds.isEmpty)

        let zeroInterval = ReminderPlanner.plan(
            ReminderPlanInput(
                now: earlyNow,
                lastDrinkTimestamp: nil,
                todayTotalML: 0,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 9 * 60,
                windowEndMinutes: 21 * 60,
                intervalMinutes: 0,
                pauseAfterGoal: true,
                dayCalendar: dayCal
            )
        )
        XCTAssertTrue(zeroInterval.isEmpty)
    }

    func testDSTSpringForwardAndFallBack() {
        let cal = nyCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)

        // Spring forward 2026-03-08: 01:59:59 EST -> 03:00:00 EDT
        let beforeSpring = date(year: 2026, month: 3, day: 8, hour: 0, minute: 30, calendar: cal)
        let springPlanned = ReminderPlanner.plan(
            ReminderPlanInput(
                now: beforeSpring,
                lastDrinkTimestamp: nil,
                todayTotalML: 0,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 1 * 60,
                windowEndMinutes: 4 * 60,
                intervalMinutes: 60,
                pauseAfterGoal: true,
                dayCalendar: dayCal,
                horizonDays: 1
            )
        )
        // 01:00 EST, +60m = 03:00 EDT, +60m = 04:00 EDT
        XCTAssertEqual(springPlanned.count, 3)
        XCTAssertEqual(springPlanned[0].fireDate, date(year: 2026, month: 3, day: 8, hour: 1, minute: 0, calendar: cal))
        XCTAssertEqual(springPlanned[1].fireDate.timeIntervalSince(springPlanned[0].fireDate), 3600, accuracy: 0.001)
        XCTAssertEqual(springPlanned[2].fireDate, date(year: 2026, month: 3, day: 8, hour: 4, minute: 0, calendar: cal))

        // Fall back 2026-11-01: 01:00-01:59 repeats (EDT then EST)
        let beforeFall = date(year: 2026, month: 11, day: 1, hour: 0, minute: 30, calendar: cal)
        let fallPlanned = ReminderPlanner.plan(
            ReminderPlanInput(
                now: beforeFall,
                lastDrinkTimestamp: nil,
                todayTotalML: 0,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 1 * 60,
                windowEndMinutes: 3 * 60,
                intervalMinutes: 60,
                pauseAfterGoal: true,
                dayCalendar: dayCal,
                horizonDays: 1
            )
        )
        // 01:00 EDT -> 01:00 EST (+1h) -> 02:00 EST (+2h) -> 03:00 EST (+3h)
        XCTAssertEqual(fallPlanned.count, 4)
        for index in 1..<fallPlanned.count {
            XCTAssertEqual(
                fallPlanned[index].fireDate.timeIntervalSince(fallPlanned[index - 1].fireDate),
                3600,
                accuracy: 0.001
            )
        }
    }

    func testCapAtSixtyReminders() {
        let cal = nyCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let now = date(year: 2026, month: 6, day: 10, hour: 0, minute: 0, calendar: cal)

        let plannedDefaultCap = ReminderPlanner.plan(
            ReminderPlanInput(
                now: now,
                lastDrinkTimestamp: nil,
                todayTotalML: 0,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 8 * 60,
                windowEndMinutes: 22 * 60,
                intervalMinutes: 30,
                pauseAfterGoal: false,
                dayCalendar: dayCal,
                horizonDays: 14,
                maxCount: 100
            )
        )
        XCTAssertEqual(plannedDefaultCap.count, 60)

        let plannedLowerCap = ReminderPlanner.plan(
            ReminderPlanInput(
                now: now,
                lastDrinkTimestamp: nil,
                todayTotalML: 0,
                todayTargetML: 2000,
                unit: .ml,
                windowStartMinutes: 8 * 60,
                windowEndMinutes: 22 * 60,
                intervalMinutes: 30,
                pauseAfterGoal: false,
                dayCalendar: dayCal,
                horizonDays: 14,
                maxCount: 12
            )
        )
        XCTAssertEqual(plannedLowerCap.count, 12)
    }
}
