import SwiftData
import XCTest
@testable import Orchard

final class StatsEngineTests: XCTestCase {
    private func utcCalendar(firstWeekday: Int = 1) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = firstWeekday
        return cal
    }

    private func date(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 12,
        minute: Int = 0,
        calendar: Calendar
    ) -> Date {
        calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        )!
    }

    func testEmptyDatasetProducesZeroedOutputsAndNilComparisons() {
        let cal = utcCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let now = date(year: 2026, month: 12, day: 14, hour: 15, calendar: cal)
        let week = StatsPeriod.current(kind: .week, dayCalendar: dayCal, now: now)

        let result = StatsEngine.computePeriodStats(
            period: week,
            entries: [],
            targetChanges: [],
            dayCalendar: dayCal,
            now: now
        )

        XCTAssertEqual(result.eligibleDaysCount, 0)
        XCTAssertEqual(result.metDaysCount, 0)
        XCTAssertEqual(result.entryCount, 0)
        XCTAssertEqual(result.averagePerDayML, 0)
        XCTAssertEqual(result.totalVolumeML, 0)
        XCTAssertEqual(result.goalHitRate, 0)
        XCTAssertEqual(result.currentStreak, 0)
        XCTAssertEqual(result.bestStreak, 0)
        XCTAssertNil(result.changeVsPreviousPeriod)
        XCTAssertEqual(result.hourlyHistogram.count, 24)
        XCTAssertTrue(result.hourlyHistogram.allSatisfy { $0.totalML == 0 && $0.count == 0 })
        XCTAssertNil(result.typicalFirstDrink)
        XCTAssertNil(result.typicalLastDrink)
        XCTAssertNil(result.bestDay)
        XCTAssertNil(result.mostUsedPreset)

        if case .daily(let points) = result.series {
            XCTAssertEqual(points.count, 7)
            XCTAssertTrue(points.allSatisfy { !$0.isEligible && $0.totalML == 0 && !$0.met })
        } else {
            XCTFail("Expected daily series for week")
        }

        let heatmap = StatsEngine.computeMonthHeatmap(
            year: 2026,
            month: 12,
            entries: [],
            targetChanges: [],
            dayCalendar: dayCal,
            now: now
        )
        XCTAssertEqual(heatmap.count, 31)
        XCTAssertTrue(heatmap.allSatisfy { $0.percentOfTarget == nil })
    }

    func testExclusionBeforeFirstEntryAndFutureDaysAndZeroEmptyDaysInWeek() {
        // Week of Dec 13 (Sun) ... Dec 19 (Sat), 2026. Today = Dec 16 (Wed).
        // First entry = Dec 14 (Mon).
        // Dec 13: before firstEverDay (excluded)
        // Dec 14: 2000 ml (met)
        // Dec 15: 0 ml (empty eligible day -> counts as 0)
        // Dec 16: 1000 ml (today, not met)
        // Dec 17..19: future (excluded)
        let cal = utcCalendar(firstWeekday: 1)
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let now = date(year: 2026, month: 12, day: 16, hour: 18, calendar: cal)
        let week = StatsPeriod.current(kind: .week, dayCalendar: dayCal, now: now)

        XCTAssertEqual(week.startDay, HydrationDay(year: 2026, month: 12, day: 13))
        XCTAssertEqual(week.endDay, HydrationDay(year: 2026, month: 12, day: 19))

        let entries = [
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 14, hour: 10, calendar: cal), amountML: 2000),
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 16, hour: 9, calendar: cal), amountML: 1000),
        ]
        let targets = [TargetChangeRecord(effectiveDay: HydrationDay(year: 2026, month: 12, day: 1), targetML: 2000)]

        let result = StatsEngine.computePeriodStats(
            period: week,
            entries: entries,
            targetChanges: targets,
            dayCalendar: dayCal,
            now: now
        )

        XCTAssertEqual(result.eligibleDaysCount, 3) // Dec 14, 15, 16
        XCTAssertEqual(result.metDaysCount, 1) // Dec 14
        XCTAssertEqual(result.totalVolumeML, 3000)
        XCTAssertEqual(result.averagePerDayML, 1000, accuracy: 0.001) // 3000 / 3
        XCTAssertEqual(result.goalHitRate, 1.0 / 3.0, accuracy: 0.0001)
        XCTAssertNil(result.changeVsPreviousPeriod) // no eligible days in previous week

        if case .daily(let points) = result.series {
            XCTAssertEqual(points.map(\.isEligible), [false, true, true, true, false, false, false])
            XCTAssertEqual(points.map(\.totalML), [0, 2000, 0, 1000, 0, 0, 0])
            XCTAssertEqual(points.map(\.met), [false, true, false, false, false, false, false])
        } else {
            XCTFail("Expected daily series")
        }
    }

    func testStreaksRespectTodayNotBreakingAndTargetChanges() {
        let cal = utcCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        // Dec 1..5 met (streak 5), Dec 6 missed, Dec 7..9 met (streak 3), Dec 10 (today) partial (1000/2500)
        let now = date(year: 2026, month: 12, day: 10, hour: 14, calendar: cal)

        let targets = [
            TargetChangeRecord(effectiveDay: HydrationDay(year: 2026, month: 12, day: 1), targetML: 2000),
            TargetChangeRecord(effectiveDay: HydrationDay(year: 2026, month: 12, day: 8), targetML: 2500),
        ]

        var entries: [StatsEntryRecord] = []
        for d in 1...5 {
            entries.append(StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: d, hour: 12, calendar: cal), amountML: 2000))
        }
        // Dec 6 missed (500 ml)
        entries.append(StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 6, hour: 12, calendar: cal), amountML: 500))
        // Dec 7 target 2000
        entries.append(StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 7, hour: 12, calendar: cal), amountML: 2000))
        // Dec 8-9 target 2500
        entries.append(StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 8, hour: 12, calendar: cal), amountML: 2500))
        entries.append(StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 9, hour: 12, calendar: cal), amountML: 2600))
        // Dec 10 (today) partial
        entries.append(StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 10, hour: 10, calendar: cal), amountML: 1000))

        let beforeTodayMet = StatsEngine.computeStreaks(
            entries: entries,
            targetChanges: targets,
            dayCalendar: dayCal,
            now: now
        )
        XCTAssertEqual(beforeTodayMet.currentStreak, 3) // Dec 7, 8, 9
        XCTAssertEqual(beforeTodayMet.bestStreak, 5) // Dec 1..5

        // Now complete today's 2500 target
        entries.append(StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 10, hour: 13, calendar: cal), amountML: 1500))
        let afterTodayMet = StatsEngine.computeStreaks(
            entries: entries,
            targetChanges: targets,
            dayCalendar: dayCal,
            now: now
        )
        XCTAssertEqual(afterTodayMet.currentStreak, 4)
        XCTAssertEqual(afterTodayMet.bestStreak, 5)
    }

    func testPreviousPeriodComparisonZeroAndPositivePreviousAverage() {
        let cal = utcCalendar(firstWeekday: 2) // Monday start
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        // Current week: Dec 14..20 (Mon Dec 14 is today -> 1 eligible day)
        // Previous week: Dec 7..13 (7 eligible days)
        let now = date(year: 2026, month: 12, day: 14, hour: 20, calendar: cal)
        let currentWeek = StatsPeriod.current(kind: .week, dayCalendar: dayCal, now: now)
        let prevWeek = currentWeek.shifted(by: -1, calendar: cal)

        XCTAssertEqual(currentWeek.startDay, HydrationDay(year: 2026, month: 12, day: 14))
        XCTAssertEqual(prevWeek.startDay, HydrationDay(year: 2026, month: 12, day: 7))
        XCTAssertEqual(prevWeek.endDay, HydrationDay(year: 2026, month: 12, day: 13))
        XCTAssertFalse(currentWeek.canAdvance(today: HydrationDay(year: 2026, month: 12, day: 14), calendar: cal))
        XCTAssertTrue(prevWeek.canAdvance(today: HydrationDay(year: 2026, month: 12, day: 14), calendar: cal))

        // Previous week has 1 entry on Dec 7 of 0 ml -> no, firstEverDay on Dec 7 with 0 ml on Dec 8..13
        // If we have 7000 ml across prev week (avg 1000/day) and 1500 ml on Dec 14 (avg 1500/day): +50% (+500 ml)
        let entries = [
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 7, hour: 12, calendar: cal), amountML: 7000),
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 14, hour: 12, calendar: cal), amountML: 1500),
        ]

        let result = StatsEngine.computePeriodStats(
            period: currentWeek,
            entries: entries,
            targetChanges: [],
            dayCalendar: dayCal,
            now: now
        )

        XCTAssertEqual(result.averagePerDayML, 1500, accuracy: 0.001)
        XCTAssertEqual(result.changeVsPreviousPeriod?.previousAveragePerDayML ?? -1, 1000, accuracy: 0.001)
        XCTAssertEqual(result.changeVsPreviousPeriod?.deltaPerDayML ?? -1, 500, accuracy: 0.001)
        XCTAssertEqual(result.changeVsPreviousPeriod?.percentageChange ?? -1, 0.5, accuracy: 0.0001)

        // When previous period has eligible days (firstEverDay = Dec 1) but 0 entries in prevWeek:
        let currentOnlyWithEarlierStart = StatsEngine.computePeriodStats(
            period: currentWeek,
            entries: [StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 14, hour: 12, calendar: cal), amountML: 1500)],
            previousPeriodEntries: [],
            targetChanges: [],
            dayCalendar: dayCal,
            now: now,
            firstEverDay: HydrationDay(year: 2026, month: 12, day: 1)
        )
        XCTAssertEqual(currentOnlyWithEarlierStart.changeVsPreviousPeriod?.previousAveragePerDayML, 0)
        XCTAssertEqual(currentOnlyWithEarlierStart.changeVsPreviousPeriod?.deltaPerDayML, 1500)
        XCTAssertNil(currentOnlyWithEarlierStart.changeVsPreviousPeriod?.percentageChange)
    }

    func testPatternsHistogramTypicalTimesBestDayAndMostUsedPresetWithDayStartHour() {
        let cal = utcCalendar()
        let dayCal = DayCalendar(dayStartHour: 4, calendar: cal)
        let now = date(year: 2026, month: 12, day: 14, hour: 22, calendar: cal)
        let month = StatsPeriod.current(kind: .month, dayCalendar: dayCal, now: now)

        let glassID = UUID()
        let bottleID = UUID()

        // Day 1 (Dec 10): 08:00 Glass (250), 23:00 Bottle (500) -> total 750
        // Day 2 (Dec 11): 09:00 Glass (250), 01:00 Dec 12 (logical Dec 11!) Bottle (500) -> total 750
        // Day 3 (Dec 12): 10:00 Glass (250), 22:00 Custom (1000) -> total 1250 (best day!)
        //
        // First drink offsets from 04:00: 240 (08:00), 300 (09:00), 360 (10:00) -> median = 300 (09:00)
        // Last drink offsets from 04:00:
        //   Dec 10 23:00 -> 19*60 = 1140
        //   Dec 11 01:00 (Dec 12 civil) -> 21*60 = 1260
        //   Dec 12 22:00 -> 18*60 = 1080
        //   Sorted: [1080, 1140, 1260] -> median = 1140 -> 23:00
        //
        // Preset counts: Glass x3 (750 ml), Bottle x2 (1000 ml). Total volume = 2750 ml.
        // Most-used preset = Glass (count 3, 750 / 2750).
        let entries = [
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 10, hour: 8, calendar: cal), amountML: 250, presetName: "Glass", presetID: glassID),
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 10, hour: 23, calendar: cal), amountML: 500, presetName: "Bottle", presetID: bottleID),
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 11, hour: 9, calendar: cal), amountML: 250, presetName: "Glass", presetID: glassID),
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 12, hour: 1, calendar: cal), amountML: 500, presetName: "Bottle", presetID: bottleID),
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 12, hour: 10, calendar: cal), amountML: 250, presetName: "Glass", presetID: glassID),
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 12, hour: 22, calendar: cal), amountML: 1000, presetName: nil, presetID: nil),
        ]

        let result = StatsEngine.computePeriodStats(
            period: month,
            entries: entries,
            targetChanges: [TargetChangeRecord(effectiveDay: HydrationDay(year: 2026, month: 12, day: 1), targetML: 1000)],
            dayCalendar: dayCal,
            now: now
        )

        XCTAssertEqual(result.typicalFirstDrink?.minutesFromMidnight, 9 * 60)
        XCTAssertEqual(result.typicalLastDrink?.minutesFromMidnight, 23 * 60)
        XCTAssertEqual(result.bestDay, BestDaySummary(day: HydrationDay(year: 2026, month: 12, day: 12), totalML: 1250, targetML: 1000))
        XCTAssertEqual(result.mostUsedPreset?.name, "Glass")
        XCTAssertEqual(result.mostUsedPreset?.count, 3)
        XCTAssertEqual(result.mostUsedPreset?.volumeML, 750)
        XCTAssertEqual(result.mostUsedPreset?.volumeShare ?? 0, 750.0 / 2750.0, accuracy: 0.0001)

        XCTAssertEqual(result.hourlyHistogram[1].count, 1)
        XCTAssertEqual(result.hourlyHistogram[1].totalML, 500)
        XCTAssertEqual(result.hourlyHistogram[8].totalML, 250)
        XCTAssertEqual(result.hourlyHistogram[22].totalML, 1000)

        // Tie-break test for presets: equal count -> higher volume wins
        let tieEntries = [
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 13, hour: 10, calendar: cal), amountML: 250, presetName: "Glass"),
            StatsEntryRecord(timestamp: date(year: 2026, month: 12, day: 13, hour: 12, calendar: cal), amountML: 500, presetName: "Bottle"),
        ]
        let tieResult = StatsEngine.computePeriodStats(
            period: month,
            entries: tieEntries,
            targetChanges: [],
            dayCalendar: dayCal,
            now: now
        )
        XCTAssertEqual(tieResult.mostUsedPreset?.name, "Bottle")
    }

    func testYearSeriesAndMonthHeatmap() {
        let cal = utcCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let now = date(year: 2026, month: 3, day: 2, hour: 12, calendar: cal)
        let yearPeriod = StatsPeriod.current(kind: .year, dayCalendar: dayCal, now: now)

        let entries = [
            StatsEntryRecord(timestamp: date(year: 2026, month: 1, day: 30, hour: 12, calendar: cal), amountML: 2000),
            StatsEntryRecord(timestamp: date(year: 2026, month: 1, day: 31, hour: 12, calendar: cal), amountML: 1000),
            // Feb 2026 has 28 days, 0 logged -> 0 avg, 28 eligible days
            StatsEntryRecord(timestamp: date(year: 2026, month: 3, day: 1, hour: 12, calendar: cal), amountML: 3000),
        ]
        let targets = [TargetChangeRecord(effectiveDay: HydrationDay(year: 2026, month: 1, day: 1), targetML: 2000)]

        let result = StatsEngine.computePeriodStats(
            period: yearPeriod,
            entries: entries,
            targetChanges: targets,
            dayCalendar: dayCal,
            now: now
        )

        if case .monthly(let months) = result.series {
            XCTAssertEqual(months.count, 12)
            // Jan: eligible Jan 30, Jan 31 (2 days), total 3000 -> avg 1500
            XCTAssertEqual(months[0].eligibleDays, 2)
            XCTAssertEqual(months[0].totalML, 3000)
            XCTAssertEqual(months[0].averagePerDayML, 1500, accuracy: 0.001)
            XCTAssertEqual(months[0].metDays, 1)
            // Feb: 28 eligible days, 0 ml
            XCTAssertEqual(months[1].eligibleDays, 28)
            XCTAssertEqual(months[1].totalML, 0)
            XCTAssertEqual(months[1].averagePerDayML, 0, accuracy: 0.001)
            // Mar: Mar 1 & Mar 2 eligible (2 days), total 3000 -> avg 1500
            XCTAssertEqual(months[2].eligibleDays, 2)
            XCTAssertEqual(months[2].totalML, 3000)
            // Apr..Dec: 0 eligible days
            XCTAssertEqual(months[3].eligibleDays, 0)
        } else {
            XCTFail("Expected monthly series for year")
        }

        // Heatmap for Jan 2026: days 1..29 nil, day 30 = 1.0, day 31 = 0.5
        let janHeatmap = StatsEngine.computeMonthHeatmap(
            year: 2026,
            month: 1,
            entries: entries,
            targetChanges: targets,
            dayCalendar: dayCal,
            now: now
        )
        XCTAssertEqual(janHeatmap.count, 31)
        XCTAssertNil(janHeatmap[0].percentOfTarget)
        XCTAssertNil(janHeatmap[28].percentOfTarget)
        XCTAssertEqual(janHeatmap[29].percentOfTarget ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(janHeatmap[30].percentOfTarget ?? -1, 0.5, accuracy: 0.001)

        // Heatmap for Mar 2026: day 1 = 1.5, day 2 = 0.0, day 3..31 = nil
        let marHeatmap = StatsEngine.computeMonthHeatmap(
            year: 2026,
            month: 3,
            entries: entries,
            targetChanges: targets,
            dayCalendar: dayCal,
            now: now,
            firstEverDay: HydrationDay(year: 2026, month: 1, day: 30)
        )
        XCTAssertEqual(marHeatmap[0].percentOfTarget ?? -1, 1.5, accuracy: 0.001)
        XCTAssertEqual(marHeatmap[1].percentOfTarget ?? -1, 0.0, accuracy: 0.001)
        XCTAssertNil(marHeatmap[2].percentOfTarget)
    }

    func testTwoYearSyntheticDatasetPerformance() {
        let cal = utcCalendar()
        let dayCal = DayCalendar(dayStartHour: 0, calendar: cal)
        let now = date(year: 2026, month: 12, day: 14, hour: 18, calendar: cal)
        let today = dayCal.today(now: now)

        var entries: [StatsEntryRecord] = []
        entries.reserveCapacity(730 * 6)
        for dayOffset in 0..<730 {
            let day = dayCal.addingDays(-dayOffset, to: today)
            for slot in 0..<6 {
                let ts = date(year: day.year, month: day.month, day: day.day, hour: 8 + slot * 2, calendar: cal)
                entries.append(
                    StatsEntryRecord(
                        timestamp: ts,
                        amountML: slot.isMultiple(of: 2) ? 250 : 500,
                        presetName: slot.isMultiple(of: 2) ? "Glass" : "Bottle"
                    )
                )
            }
        }

        let yearPeriod = StatsPeriod.current(kind: .year, dayCalendar: dayCal, now: now)
        let targets = [
            TargetChangeRecord(effectiveDay: dayCal.addingDays(-729, to: today), targetML: 2000),
            TargetChangeRecord(effectiveDay: dayCal.addingDays(-200, to: today), targetML: 2400),
        ]

        let clock = ContinuousClock()
        var lastResult: PeriodStatsResult?
        let elapsed = clock.measure {
            lastResult = StatsEngine.computePeriodStats(
                period: yearPeriod,
                entries: entries,
                targetChanges: targets,
                dayCalendar: dayCal,
                now: now
            )
        }

        XCTAssertNotNil(lastResult)
        XCTAssertGreaterThan(lastResult?.entryCount ?? 0, 1500)
        XCTAssertLessThan(elapsed, .seconds(0.5))
    }

    #if DEBUG
    @MainActor
    func testDebugDataSeederSeedsTwoYearsAndClearsFast() throws {
        let container = try Persistence.inMemory()
        let suiteName = "com.wattery.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let settings = WatterySettings(defaults: defaults)
        let service = HydrationService(context: container.mainContext, settings: settings)

        let inserted = try DebugDataSeeder.seedTwoYears(using: service)
        XCTAssertGreaterThan(inserted, 3000)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<DrinkEntry>()), inserted)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<TargetChange>()), 3)
        XCTAssertEqual(service.changeRevision, 1)

        // Verify bounded SwiftData predicates & propertiesToFetch used by HistoryView and WatteryStatsView
        let dayCal = service.dayCalendar
        let today = dayCal.today()
        var earliestDescriptor = FetchDescriptor<DrinkEntry>(
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        earliestDescriptor.fetchLimit = 1
        earliestDescriptor.propertiesToFetch = [\.timestamp]
        let earliest = try container.mainContext.fetch(earliestDescriptor).first
        XCTAssertNotNil(earliest)

        let windowStart = dayCal.addingDays(-89, to: today)
        let startDate = dayCal.interval(for: windowStart).start
        let endDate = dayCal.interval(for: today).end
        var boundedDescriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp >= startDate && $0.timestamp < endDate }
        )
        boundedDescriptor.propertiesToFetch = [\.timestamp, \.amountML, \.presetName, \.presetID]
        let boundedEntries = try container.mainContext.fetch(boundedDescriptor)
        XCTAssertGreaterThan(boundedEntries.count, 300)
        XCTAssertLessThan(boundedEntries.count, inserted)

        try DebugDataSeeder.clearAllDrinkData(using: service)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<DrinkEntry>()), 0)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<TargetChange>()), 0)
        XCTAssertEqual(service.changeRevision, 2)
    }
    #endif
}
