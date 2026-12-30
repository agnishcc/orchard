import Foundation

/// Lightweight, `Sendable` snapshot of a `DrinkEntry` for pure stats calculations.
struct StatsEntryRecord: Hashable, Sendable {
    let timestamp: Date
    let amountML: Int
    let presetName: String?
    let presetID: UUID?

    init(
        timestamp: Date,
        amountML: Int,
        presetName: String? = nil,
        presetID: UUID? = nil
    ) {
        self.timestamp = timestamp
        self.amountML = amountML
        self.presetName = presetName
        self.presetID = presetID
    }

    init(_ entry: DrinkEntry) {
        self.init(
            timestamp: entry.timestamp,
            amountML: entry.amountML,
            presetName: entry.presetName,
            presetID: entry.presetID
        )
    }
}

/// Lightweight, `Sendable` snapshot of a `TargetChange` for pure stats calculations.
struct TargetChangeRecord: Hashable, Sendable {
    let effectiveDay: HydrationDay
    let targetML: Int

    init(effectiveDay: HydrationDay, targetML: Int) {
        self.effectiveDay = effectiveDay
        self.targetML = targetML
    }

    init(_ change: TargetChange) {
        self.init(effectiveDay: change.effectiveDay, targetML: change.targetML)
    }
}

enum StatsPeriodKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case week
    case month
    case year

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: String(localized: "Week")
        case .month: String(localized: "Month")
        case .year: String(localized: "Year")
        }
    }
}

struct StatsPeriod: Hashable, Sendable {
    let kind: StatsPeriodKind
    let startDay: HydrationDay
    let endDay: HydrationDay

    static func current(
        kind: StatsPeriodKind,
        dayCalendar: DayCalendar,
        now: Date = .now
    ) -> StatsPeriod {
        containing(dayCalendar.today(now: now), kind: kind, calendar: dayCalendar.calendar)
    }

    static func containing(
        _ day: HydrationDay,
        kind: StatsPeriodKind,
        calendar: Calendar = .current
    ) -> StatsPeriod {
        switch kind {
        case .week:
            let anchor = noonDate(for: day, calendar: calendar)
            if let weekInterval = calendar.dateInterval(of: .weekOfYear, for: anchor) {
                let start = civilDay(for: weekInterval.start, calendar: calendar)
                let lastMoment = calendar.date(byAdding: .day, value: -1, to: weekInterval.end) ?? weekInterval.start
                let end = civilDay(for: lastMoment, calendar: calendar)
                return StatsPeriod(kind: .week, startDay: start, endDay: max(start, end))
            }
            let dayCal = DayCalendar(dayStartHour: 0, calendar: calendar)
            let end = dayCal.addingDays(6, to: day)
            return StatsPeriod(kind: .week, startDay: day, endDay: end)

        case .month:
            let start = HydrationDay(year: day.year, month: day.month, day: 1)
            let anchor = noonDate(for: start, calendar: calendar)
            let dayCount = calendar.range(of: .day, in: .month, for: anchor)?.count ?? 30
            let end = HydrationDay(year: day.year, month: day.month, day: dayCount)
            return StatsPeriod(kind: .month, startDay: start, endDay: end)

        case .year:
            let start = HydrationDay(year: day.year, month: 1, day: 1)
            let end = HydrationDay(year: day.year, month: 12, day: 31)
            return StatsPeriod(kind: .year, startDay: start, endDay: end)
        }
    }

    func shifted(by offset: Int, calendar: Calendar = .current) -> StatsPeriod {
        guard offset != 0 else { return self }
        switch kind {
        case .week:
            let dayCal = DayCalendar(dayStartHour: 0, calendar: calendar)
            let shiftedStart = dayCal.addingDays(offset * 7, to: startDay)
            return StatsPeriod.containing(shiftedStart, kind: .week, calendar: calendar)

        case .month:
            let anchor = Self.noonDate(for: startDay, calendar: calendar)
            let shifted = calendar.date(byAdding: .month, value: offset, to: anchor) ?? anchor
            let comps = calendar.dateComponents([.year, .month], from: shifted)
            let monthStart = HydrationDay(
                year: comps.year ?? startDay.year,
                month: comps.month ?? startDay.month,
                day: 1
            )
            return StatsPeriod.containing(monthStart, kind: .month, calendar: calendar)

        case .year:
            let targetYear = startDay.year + offset
            return StatsPeriod.containing(
                HydrationDay(year: targetYear, month: 1, day: 1),
                kind: .year,
                calendar: calendar
            )
        }
    }

    func canAdvance(today: HydrationDay, calendar: Calendar = .current) -> Bool {
        shifted(by: 1, calendar: calendar).startDay <= today
    }

    func dateInterval(dayCalendar: DayCalendar) -> DateInterval {
        let start = dayCalendar.interval(for: startDay).start
        let end = dayCalendar.interval(for: endDay).end
        return DateInterval(start: start, end: max(start, end))
    }

    func contains(_ day: HydrationDay) -> Bool {
        day >= startDay && day <= endDay
    }

    func formattedTitle(calendar: Calendar = .current) -> String {
        switch kind {
        case .week:
            let startDate = Self.noonDate(for: startDay, calendar: calendar)
            let endDate = Self.noonDate(for: endDay, calendar: calendar)
            let formatter = DateIntervalFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(from: startDate, to: endDate)

        case .month:
            let startDate = Self.noonDate(for: startDay, calendar: calendar)
            var style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
                .month(.wide)
                .year()
            style.locale = calendar.locale ?? .current
            return startDate.formatted(style)

        case .year:
            return String(startDay.year)
        }
    }

    fileprivate static func noonDate(for day: HydrationDay, calendar: Calendar) -> Date {
        calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        ) ?? day.canonicalUTCDate
    }

    fileprivate static func civilDay(for date: Date, calendar: Calendar) -> HydrationDay {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return HydrationDay(
            year: components.year ?? 1970,
            month: components.month ?? 1,
            day: components.day ?? 1
        )
    }
}

struct DailySeriesPoint: Identifiable, Equatable, Sendable {
    let day: HydrationDay
    let totalML: Int
    let targetML: Int
    let met: Bool
    let isEligible: Bool

    var id: Int { day.dayKey }
}

struct MonthlySeriesPoint: Identifiable, Equatable, Sendable {
    let year: Int
    let month: Int
    let totalML: Int
    let averagePerDayML: Double
    let targetML: Int
    let eligibleDays: Int
    let metDays: Int

    var id: Int { year * 100 + month }
}

enum StatsSeries: Equatable, Sendable {
    case daily([DailySeriesPoint])
    case monthly([MonthlySeriesPoint])
}

struct PeriodComparison: Equatable, Sendable {
    let previousAveragePerDayML: Double
    let deltaPerDayML: Double
    let percentageChange: Double?
}

struct HourlyBucket: Identifiable, Equatable, Sendable {
    let hour: Int
    let totalML: Int
    let count: Int

    var id: Int { hour }
}

struct TypicalDrinkTime: Equatable, Sendable {
    let minutesFromDayStart: Int
    let minutesFromMidnight: Int

    var hour: Int { minutesFromMidnight / 60 }
    var minute: Int { minutesFromMidnight % 60 }

    func date(on referenceDate: Date = .now, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: referenceDate) ?? referenceDate
    }
}

struct BestDaySummary: Equatable, Sendable {
    let day: HydrationDay
    let totalML: Int
    let targetML: Int
}

struct MostUsedPresetSummary: Equatable, Sendable {
    let name: String
    let count: Int
    let volumeML: Int
    let volumeShare: Double
}

struct MonthHeatmapCell: Identifiable, Equatable, Sendable {
    let day: HydrationDay
    let totalML: Int
    let targetML: Int
    let percentOfTarget: Double?

    var id: Int { day.dayKey }
}

struct StreakSummary: Equatable, Sendable {
    let currentStreak: Int
    let bestStreak: Int
}

struct PeriodStatsResult: Equatable, Sendable {
    let period: StatsPeriod
    let series: StatsSeries
    let referenceTargetML: Int
    let eligibleDaysCount: Int
    let metDaysCount: Int
    let entryCount: Int
    let averagePerDayML: Double
    let totalVolumeML: Int
    let goalHitRate: Double
    let currentStreak: Int
    let bestStreak: Int
    let changeVsPreviousPeriod: PeriodComparison?
    let hourlyHistogram: [HourlyBucket]
    let typicalFirstDrink: TypicalDrinkTime?
    let typicalLastDrink: TypicalDrinkTime?
    let bestDay: BestDaySummary?
    let mostUsedPreset: MostUsedPresetSummary?
}

enum StatsEngine {
    /// Computes period statistics, chart series, comparisons, and patterns purely from value records.
    static func computePeriodStats(
        period: StatsPeriod,
        entries: [StatsEntryRecord],
        previousPeriodEntries: [StatsEntryRecord]? = nil,
        streakEntries: [StatsEntryRecord]? = nil,
        precomputedStreaks: StreakSummary? = nil,
        targetChanges: [TargetChangeRecord],
        dayCalendar: DayCalendar,
        now: Date = .now,
        firstEverDay: HydrationDay? = nil,
        defaultTargetML: Int = TargetResolver.defaultTargetML
    ) -> PeriodStatsResult {
        let today = dayCalendar.today(now: now)
        let sortedTargets = sortedTargetChanges(targetChanges)

        let resolvedFirstDay: HydrationDay? = {
            if let firstEverDay {
                return firstEverDay
            }
            let source = streakEntries ?? entries
            return source.map { dayCalendar.day(for: $0.timestamp) }.min()
        }()

        let streaks: StreakSummary = {
            if let precomputedStreaks {
                return precomputedStreaks
            }
            return computeStreaks(
                entries: streakEntries ?? entries,
                sortedTargetChanges: sortedTargets,
                dayCalendar: dayCalendar,
                today: today,
                firstEverDay: resolvedFirstDay,
                defaultTargetML: defaultTargetML
            )
        }()

        let periodData = aggregatePeriod(
            period: period,
            entries: entries,
            sortedTargetChanges: sortedTargets,
            dayCalendar: dayCalendar,
            today: today,
            firstEverDay: resolvedFirstDay,
            defaultTargetML: defaultTargetML
        )

        let previousPeriod = period.shifted(by: -1, calendar: dayCalendar.calendar)
        let prevSource = previousPeriodEntries ?? entries
        let prevSummary = aggregateEligibleSummary(
            period: previousPeriod,
            entries: prevSource,
            sortedTargetChanges: sortedTargets,
            dayCalendar: dayCalendar,
            today: today,
            firstEverDay: resolvedFirstDay,
            defaultTargetML: defaultTargetML
        )

        let comparison: PeriodComparison?
        if periodData.eligibleDaysCount > 0, prevSummary.eligibleDaysCount > 0 {
            let delta = periodData.averagePerDayML - prevSummary.averagePerDayML
            let pct: Double? = prevSummary.averagePerDayML > 0
                ? delta / prevSummary.averagePerDayML
                : nil
            comparison = PeriodComparison(
                previousAveragePerDayML: prevSummary.averagePerDayML,
                deltaPerDayML: delta,
                percentageChange: pct
            )
        } else {
            comparison = nil
        }

        let referenceDay = min(period.endDay, today)
        let referenceTargetML = resolvedTarget(
            for: referenceDay,
            sortedTargetChanges: sortedTargets,
            defaultTargetML: defaultTargetML
        )

        return PeriodStatsResult(
            period: period,
            series: periodData.series,
            referenceTargetML: referenceTargetML,
            eligibleDaysCount: periodData.eligibleDaysCount,
            metDaysCount: periodData.metDaysCount,
            entryCount: periodData.entryCount,
            averagePerDayML: periodData.averagePerDayML,
            totalVolumeML: periodData.totalVolumeML,
            goalHitRate: periodData.goalHitRate,
            currentStreak: streaks.currentStreak,
            bestStreak: streaks.bestStreak,
            changeVsPreviousPeriod: comparison,
            hourlyHistogram: periodData.hourlyHistogram,
            typicalFirstDrink: periodData.typicalFirstDrink,
            typicalLastDrink: periodData.typicalLastDrink,
            bestDay: periodData.bestDay,
            mostUsedPreset: periodData.mostUsedPreset
        )
    }

    /// Computes all-time current and best streak respecting `firstEverDay` and the "today doesn't break a streak until it ends" rule.
    static func computeStreaks(
        entries: [StatsEntryRecord],
        targetChanges: [TargetChangeRecord],
        dayCalendar: DayCalendar,
        now: Date = .now,
        firstEverDay: HydrationDay? = nil,
        defaultTargetML: Int = TargetResolver.defaultTargetML
    ) -> StreakSummary {
        let today = dayCalendar.today(now: now)
        let resolvedFirstDay = firstEverDay ?? entries.map { dayCalendar.day(for: $0.timestamp) }.min()
        let sortedTargets = sortedTargetChanges(targetChanges)
        return computeStreaks(
            entries: entries,
            sortedTargetChanges: sortedTargets,
            dayCalendar: dayCalendar,
            today: today,
            firstEverDay: resolvedFirstDay,
            defaultTargetML: defaultTargetML
        )
    }

    /// Computes all-time current and best streak from pre-aggregated daily totals.
    static func computeStreaks(
        dailyTotals: [HydrationDay: Int],
        targetChanges: [TargetChangeRecord],
        dayCalendar: DayCalendar,
        now: Date = .now,
        firstEverDay: HydrationDay? = nil,
        defaultTargetML: Int = TargetResolver.defaultTargetML
    ) -> StreakSummary {
        let today = dayCalendar.today(now: now)
        let resolvedFirstDay = firstEverDay ?? dailyTotals.keys.min()
        let sortedTargets = sortedTargetChanges(targetChanges)
        return computeStreaks(
            dailyTotals: dailyTotals,
            sortedTargetChanges: sortedTargets,
            dayCalendar: dayCalendar,
            today: today,
            firstEverDay: resolvedFirstDay,
            defaultTargetML: defaultTargetML
        )
    }

    /// Computes heatmap cells for a calendar month.
    static func computeMonthHeatmap(
        year: Int,
        month: Int,
        entries: [StatsEntryRecord],
        targetChanges: [TargetChangeRecord],
        dayCalendar: DayCalendar,
        now: Date = .now,
        firstEverDay: HydrationDay? = nil,
        defaultTargetML: Int = TargetResolver.defaultTargetML
    ) -> [MonthHeatmapCell] {
        let today = dayCalendar.today(now: now)
        let resolvedFirstDay = firstEverDay ?? entries.map { dayCalendar.day(for: $0.timestamp) }.min()
        let sortedTargets = sortedTargetChanges(targetChanges)
        let period = StatsPeriod.containing(
            HydrationDay(year: year, month: month, day: 1),
            kind: .month,
            calendar: dayCalendar.calendar
        )

        var dailyTotals: [HydrationDay: Int] = [:]
        for entry in entries {
            let day = dayCalendar.day(for: entry.timestamp)
            guard period.contains(day) else { continue }
            dailyTotals[day, default: 0] += entry.amountML
        }

        var cells: [MonthHeatmapCell] = []
        var cursor = period.startDay
        var targetWalker = TargetWalker(sortedChanges: sortedTargets, defaultTargetML: defaultTargetML)

        while cursor <= period.endDay {
            let targetML = targetWalker.target(for: cursor)
            let isEligible = resolvedFirstDay.map { cursor >= $0 && cursor <= today } ?? false
            let totalML = isEligible ? dailyTotals[cursor, default: 0] : 0
            let percent: Double? = if isEligible && targetML > 0 {
                Double(totalML) / Double(targetML)
            } else {
                nil
            }
            cells.append(
                MonthHeatmapCell(
                    day: cursor,
                    totalML: totalML,
                    targetML: targetML,
                    percentOfTarget: percent
                )
            )
            cursor = dayCalendar.addingDays(1, to: cursor)
        }

        return cells
    }

    // MARK: - Internal helpers

    private struct AggregatedPeriodData {
        let series: StatsSeries
        let eligibleDaysCount: Int
        let metDaysCount: Int
        let entryCount: Int
        let averagePerDayML: Double
        let totalVolumeML: Int
        let goalHitRate: Double
        let hourlyHistogram: [HourlyBucket]
        let typicalFirstDrink: TypicalDrinkTime?
        let typicalLastDrink: TypicalDrinkTime?
        let bestDay: BestDaySummary?
        let mostUsedPreset: MostUsedPresetSummary?
    }

    private struct EligibleSummary {
        let eligibleDaysCount: Int
        let totalVolumeML: Int
        var averagePerDayML: Double {
            eligibleDaysCount > 0 ? Double(totalVolumeML) / Double(eligibleDaysCount) : 0
        }
    }

    private struct TargetWalker {
        private let sortedChanges: [TargetChangeRecord]
        private let defaultTargetML: Int
        private var index: Int = 0

        init(sortedChanges: [TargetChangeRecord], defaultTargetML: Int) {
            self.sortedChanges = sortedChanges
            self.defaultTargetML = defaultTargetML
        }

        mutating func target(for day: HydrationDay) -> Int {
            while index < sortedChanges.count, sortedChanges[index].effectiveDay <= day {
                index += 1
            }
            if index == 0 {
                return defaultTargetML
            }
            return sortedChanges[index - 1].targetML
        }
    }

    private static func sortedTargetChanges(_ changes: [TargetChangeRecord]) -> [TargetChangeRecord] {
        // Deduplicate by effectiveDay keeping the last record if multiple exist, sorted ascending.
        var byDay: [HydrationDay: Int] = [:]
        byDay.reserveCapacity(changes.count)
        for change in changes {
            byDay[change.effectiveDay] = change.targetML
        }
        return byDay
            .map { TargetChangeRecord(effectiveDay: $0.key, targetML: $0.value) }
            .sorted { $0.effectiveDay < $1.effectiveDay }
    }

    private static func resolvedTarget(
        for day: HydrationDay,
        sortedTargetChanges: [TargetChangeRecord],
        defaultTargetML: Int
    ) -> Int {
        var result = defaultTargetML
        for change in sortedTargetChanges {
            if change.effectiveDay <= day {
                result = change.targetML
            } else {
                break
            }
        }
        return result
    }

    private static func computeStreaks(
        entries: [StatsEntryRecord],
        sortedTargetChanges: [TargetChangeRecord],
        dayCalendar: DayCalendar,
        today: HydrationDay,
        firstEverDay: HydrationDay?,
        defaultTargetML: Int
    ) -> StreakSummary {
        var dailyTotals: [HydrationDay: Int] = [:]
        for entry in entries {
            let day = dayCalendar.day(for: entry.timestamp)
            if day <= today {
                dailyTotals[day, default: 0] += entry.amountML
            }
        }
        return computeStreaks(
            dailyTotals: dailyTotals,
            sortedTargetChanges: sortedTargetChanges,
            dayCalendar: dayCalendar,
            today: today,
            firstEverDay: firstEverDay,
            defaultTargetML: defaultTargetML
        )
    }

    private static func computeStreaks(
        dailyTotals: [HydrationDay: Int],
        sortedTargetChanges: [TargetChangeRecord],
        dayCalendar: DayCalendar,
        today: HydrationDay,
        firstEverDay: HydrationDay?,
        defaultTargetML: Int
    ) -> StreakSummary {
        guard let firstEverDay, firstEverDay <= today else {
            return StreakSummary(currentStreak: 0, bestStreak: 0)
        }

        var runningStreak = 0
        var bestStreak = 0
        var cursor = firstEverDay
        var targetWalker = TargetWalker(sortedChanges: sortedTargetChanges, defaultTargetML: defaultTargetML)

        while cursor <= today {
            let total = dailyTotals[cursor, default: 0]
            let target = targetWalker.target(for: cursor)
            if total >= target {
                runningStreak += 1
                if runningStreak > bestStreak {
                    bestStreak = runningStreak
                }
            } else if cursor < today {
                runningStreak = 0
            }
            cursor = dayCalendar.addingDays(1, to: cursor)
        }

        return StreakSummary(currentStreak: runningStreak, bestStreak: bestStreak)
    }

    private static func aggregateEligibleSummary(
        period: StatsPeriod,
        entries: [StatsEntryRecord],
        sortedTargetChanges: [TargetChangeRecord],
        dayCalendar: DayCalendar,
        today: HydrationDay,
        firstEverDay: HydrationDay?,
        defaultTargetML: Int
    ) -> EligibleSummary {
        guard let firstEverDay else {
            return EligibleSummary(eligibleDaysCount: 0, totalVolumeML: 0)
        }

        let effectiveStart = max(period.startDay, firstEverDay)
        let effectiveEnd = min(period.endDay, today)
        guard effectiveStart <= effectiveEnd else {
            return EligibleSummary(eligibleDaysCount: 0, totalVolumeML: 0)
        }

        var totalML = 0
        for entry in entries {
            let day = dayCalendar.day(for: entry.timestamp)
            if day >= effectiveStart && day <= effectiveEnd {
                totalML += entry.amountML
            }
        }

        let eligibleCount = dayCountInclusive(from: effectiveStart, to: effectiveEnd, dayCalendar: dayCalendar)
        return EligibleSummary(eligibleDaysCount: eligibleCount, totalVolumeML: totalML)
    }

    private static func aggregatePeriod(
        period: StatsPeriod,
        entries: [StatsEntryRecord],
        sortedTargetChanges: [TargetChangeRecord],
        dayCalendar: DayCalendar,
        today: HydrationDay,
        firstEverDay: HydrationDay?,
        defaultTargetML: Int
    ) -> AggregatedPeriodData {
        var dailyTotals: [HydrationDay: Int] = [:]
        var hourTotals = Array(repeating: 0, count: 24)
        var hourCounts = Array(repeating: 0, count: 24)

        var firstPerDay: [HydrationDay: StatsEntryRecord] = [:]
        var lastPerDay: [HydrationDay: StatsEntryRecord] = [:]

        struct PresetAccumulator {
            var name: String
            var count: Int
            var volumeML: Int
        }
        enum PresetGroupKey: Hashable {
            case id(UUID)
            case name(String)
        }
        var presetStats: [PresetGroupKey: PresetAccumulator] = [:]

        var periodTotalML = 0
        var periodEntryCount = 0

        for entry in entries {
            let day = dayCalendar.day(for: entry.timestamp)
            guard period.contains(day), day <= today else { continue }
            if let firstEverDay, day < firstEverDay { continue }

            periodEntryCount += 1
            periodTotalML += entry.amountML
            dailyTotals[day, default: 0] += entry.amountML

            let hour = dayCalendar.calendar.component(.hour, from: entry.timestamp)
            if (0..<24).contains(hour) {
                hourTotals[hour] += entry.amountML
                hourCounts[hour] += 1
            }

            if let existingFirst = firstPerDay[day] {
                if entry.timestamp < existingFirst.timestamp {
                    firstPerDay[day] = entry
                }
            } else {
                firstPerDay[day] = entry
            }

            if let existingLast = lastPerDay[day] {
                if entry.timestamp > existingLast.timestamp {
                    lastPerDay[day] = entry
                }
            } else {
                lastPerDay[day] = entry
            }

            if let presetName = entry.presetName, !presetName.isEmpty {
                let key: PresetGroupKey = if let presetID = entry.presetID {
                    .id(presetID)
                } else {
                    .name(presetName)
                }
                if var acc = presetStats[key] {
                    acc.count += 1
                    acc.volumeML += entry.amountML
                    acc.name = presetName
                    presetStats[key] = acc
                } else {
                    presetStats[key] = PresetAccumulator(name: presetName, count: 1, volumeML: entry.amountML)
                }
            }
        }

        // Build series & compute eligible/met counts
        var targetWalker = TargetWalker(sortedChanges: sortedTargetChanges, defaultTargetML: defaultTargetML)
        var eligibleDaysCount = 0
        var metDaysCount = 0
        var bestDay: BestDaySummary?

        let series: StatsSeries
        switch period.kind {
        case .week, .month:
            var points: [DailySeriesPoint] = []
            var cursor = period.startDay
            while cursor <= period.endDay {
                let targetML = targetWalker.target(for: cursor)
                let isEligible = firstEverDay.map { cursor >= $0 && cursor <= today } ?? false
                let totalML = isEligible ? dailyTotals[cursor, default: 0] : 0
                let met = isEligible && totalML >= targetML

                if isEligible {
                    eligibleDaysCount += 1
                    if met {
                        metDaysCount += 1
                    }
                    if totalML > 0 || dailyTotals[cursor] != nil {
                        if let currentBest = bestDay {
                            if totalML > currentBest.totalML || (totalML == currentBest.totalML && cursor > currentBest.day) {
                                bestDay = BestDaySummary(day: cursor, totalML: totalML, targetML: targetML)
                            }
                        } else {
                            bestDay = BestDaySummary(day: cursor, totalML: totalML, targetML: targetML)
                        }
                    }
                }

                points.append(
                    DailySeriesPoint(
                        day: cursor,
                        totalML: totalML,
                        targetML: targetML,
                        met: met,
                        isEligible: isEligible
                    )
                )
                cursor = dayCalendar.addingDays(1, to: cursor)
            }
            series = .daily(points)

        case .year:
            var monthlyPoints: [MonthlySeriesPoint] = []
            var cursor = period.startDay
            let year = period.startDay.year

            for month in 1...12 {
                var monthTotalML = 0
                var monthEligibleDays = 0
                var monthMetDays = 0
                var monthTargetSum = 0
                var lastDayTarget = defaultTargetML

                while cursor.year == year && cursor.month == month && cursor <= period.endDay {
                    let targetML = targetWalker.target(for: cursor)
                    lastDayTarget = targetML
                    let isEligible = firstEverDay.map { cursor >= $0 && cursor <= today } ?? false
                    if isEligible {
                        let totalML = dailyTotals[cursor, default: 0]
                        monthTotalML += totalML
                        monthEligibleDays += 1
                        monthTargetSum += targetML
                        if totalML >= targetML {
                            monthMetDays += 1
                        }
                        if dailyTotals[cursor] != nil {
                            if let currentBest = bestDay {
                                if totalML > currentBest.totalML || (totalML == currentBest.totalML && cursor > currentBest.day) {
                                    bestDay = BestDaySummary(day: cursor, totalML: totalML, targetML: targetML)
                                }
                            } else {
                                bestDay = BestDaySummary(day: cursor, totalML: totalML, targetML: targetML)
                            }
                        }
                    }
                    cursor = dayCalendar.addingDays(1, to: cursor)
                }

                eligibleDaysCount += monthEligibleDays
                metDaysCount += monthMetDays

                let avgML = monthEligibleDays > 0
                    ? Double(monthTotalML) / Double(monthEligibleDays)
                    : 0
                let refTarget = monthEligibleDays > 0
                    ? Int((Double(monthTargetSum) / Double(monthEligibleDays)).rounded())
                    : lastDayTarget

                monthlyPoints.append(
                    MonthlySeriesPoint(
                        year: year,
                        month: month,
                        totalML: monthTotalML,
                        averagePerDayML: avgML,
                        targetML: refTarget,
                        eligibleDays: monthEligibleDays,
                        metDays: monthMetDays
                    )
                )
            }
            series = .monthly(monthlyPoints)
        }

        let averagePerDayML = eligibleDaysCount > 0
            ? Double(periodTotalML) / Double(eligibleDaysCount)
            : 0
        let goalHitRate = eligibleDaysCount > 0
            ? Double(metDaysCount) / Double(eligibleDaysCount)
            : 0

        let hourlyHistogram = (0..<24).map { hour in
            HourlyBucket(hour: hour, totalML: hourTotals[hour], count: hourCounts[hour])
        }

        let firstOffsets = firstPerDay.values.map {
            minutesFromDayStart(for: $0.timestamp, dayCalendar: dayCalendar)
        }
        let lastOffsets = lastPerDay.values.map {
            minutesFromDayStart(for: $0.timestamp, dayCalendar: dayCalendar)
        }

        let typicalFirstDrink = medianMinutes(firstOffsets).map { offset in
            TypicalDrinkTime(
                minutesFromDayStart: offset,
                minutesFromMidnight: (offset + dayCalendar.dayStartHour * 60) % 1440
            )
        }
        let typicalLastDrink = medianMinutes(lastOffsets).map { offset in
            TypicalDrinkTime(
                minutesFromDayStart: offset,
                minutesFromMidnight: (offset + dayCalendar.dayStartHour * 60) % 1440
            )
        }

        let mostUsedPreset: MostUsedPresetSummary? = presetStats.values
            .max { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count < rhs.count }
                if lhs.volumeML != rhs.volumeML { return lhs.volumeML < rhs.volumeML }
                return lhs.name > rhs.name
            }
            .map { winner in
                MostUsedPresetSummary(
                    name: winner.name,
                    count: winner.count,
                    volumeML: winner.volumeML,
                    volumeShare: periodTotalML > 0 ? Double(winner.volumeML) / Double(periodTotalML) : 0
                )
            }

        return AggregatedPeriodData(
            series: series,
            eligibleDaysCount: eligibleDaysCount,
            metDaysCount: metDaysCount,
            entryCount: periodEntryCount,
            averagePerDayML: averagePerDayML,
            totalVolumeML: periodTotalML,
            goalHitRate: goalHitRate,
            hourlyHistogram: hourlyHistogram,
            typicalFirstDrink: typicalFirstDrink,
            typicalLastDrink: typicalLastDrink,
            bestDay: bestDay,
            mostUsedPreset: mostUsedPreset
        )
    }

    private static func dayCountInclusive(
        from start: HydrationDay,
        to end: HydrationDay,
        dayCalendar: DayCalendar
    ) -> Int {
        guard start <= end else { return 0 }
        let startAnchor = StatsPeriod.noonDate(for: start, calendar: dayCalendar.calendar)
        let endAnchor = StatsPeriod.noonDate(for: end, calendar: dayCalendar.calendar)
        let days = dayCalendar.calendar.dateComponents([.day], from: startAnchor, to: endAnchor).day ?? 0
        return max(1, days + 1)
    }

    private static func minutesFromDayStart(for date: Date, dayCalendar: DayCalendar) -> Int {
        let comps = dayCalendar.calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let startMinutes = dayCalendar.dayStartHour * 60
        return (minuteOfDay - startMinutes + 1440) % 1440
    }

    private static func medianMinutes(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return Int((Double(sorted[mid - 1] + sorted[mid]) / 2.0).rounded())
        }
        return sorted[mid]
    }
}
