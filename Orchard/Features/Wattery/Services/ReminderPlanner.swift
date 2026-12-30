import Foundation

struct ReminderPlanInput: Sendable {
    let now: Date
    let lastDrinkTimestamp: Date?
    let todayTotalML: Int
    let todayTargetML: Int
    let futureDayTargetML: Int
    let unit: VolumeUnit
    let windowStartMinutes: Int
    let windowEndMinutes: Int
    let intervalMinutes: Int
    let pauseAfterGoal: Bool
    let dayCalendar: DayCalendar
    let horizonDays: Int
    let maxCount: Int

    init(
        now: Date,
        lastDrinkTimestamp: Date?,
        todayTotalML: Int,
        todayTargetML: Int,
        futureDayTargetML: Int? = nil,
        unit: VolumeUnit,
        windowStartMinutes: Int,
        windowEndMinutes: Int,
        intervalMinutes: Int,
        pauseAfterGoal: Bool,
        dayCalendar: DayCalendar,
        horizonDays: Int = 7,
        maxCount: Int = 60
    ) {
        self.now = now
        self.lastDrinkTimestamp = lastDrinkTimestamp
        self.todayTotalML = todayTotalML
        self.todayTargetML = todayTargetML
        self.futureDayTargetML = futureDayTargetML ?? todayTargetML
        self.unit = unit
        self.windowStartMinutes = windowStartMinutes
        self.windowEndMinutes = windowEndMinutes
        self.intervalMinutes = intervalMinutes
        self.pauseAfterGoal = pauseAfterGoal
        self.dayCalendar = dayCalendar
        self.horizonDays = horizonDays
        self.maxCount = maxCount
    }
}

struct PlannedReminder: Equatable, Sendable {
    let fireDate: Date
    let title: String
    let body: String
}

enum ReminderPlanner {
    static let maxAllowedCount = 60
    static var defaultTitle: String { String(localized: "Drink Water") }

    static func plan(_ input: ReminderPlanInput) -> [PlannedReminder] {
        let limit = min(input.maxCount, maxAllowedCount)
        guard limit > 0,
              input.horizonDays > 0,
              input.intervalMinutes > 0,
              (0..<1_440).contains(input.windowStartMinutes),
              (0..<1_440).contains(input.windowEndMinutes),
              input.windowEndMinutes > input.windowStartMinutes
        else {
            return []
        }

        let intervalSeconds = TimeInterval(input.intervalMinutes * 60)
        let today = input.dayCalendar.today(now: input.now)
        var results: [PlannedReminder] = []
        results.reserveCapacity(limit)

        for dayOffset in 0..<input.horizonDays {
            if results.count >= limit {
                break
            }
            if dayOffset == 0, input.pauseAfterGoal, input.todayTotalML >= input.todayTargetML {
                continue
            }

            let day = input.dayCalendar.addingDays(dayOffset, to: today)
            guard let (windowStart, windowEnd) = windowBounds(
                for: day,
                startMinutes: input.windowStartMinutes,
                endMinutes: input.windowEndMinutes,
                calendar: input.dayCalendar.calendar
            ) else {
                continue
            }

            var candidate = initialCandidate(
                dayOffset: dayOffset,
                today: today,
                windowStart: windowStart,
                input: input,
                intervalSeconds: intervalSeconds
            )

            if candidate <= input.now {
                let elapsed = input.now.timeIntervalSince(candidate)
                let steps = max(0, floor(elapsed / intervalSeconds))
                candidate = candidate.addingTimeInterval(steps * intervalSeconds)
                while candidate <= input.now {
                    candidate = candidate.addingTimeInterval(intervalSeconds)
                }
            }

            let body = messageBody(dayOffset: dayOffset, input: input)

            while candidate <= windowEnd && results.count < limit {
                results.append(
                    PlannedReminder(
                        fireDate: candidate,
                        title: defaultTitle,
                        body: body
                    )
                )
                candidate = candidate.addingTimeInterval(intervalSeconds)
            }
        }

        return results
    }

    private static func initialCandidate(
        dayOffset: Int,
        today: HydrationDay,
        windowStart: Date,
        input: ReminderPlanInput,
        intervalSeconds: TimeInterval
    ) -> Date {
        guard dayOffset == 0, let lastDrink = input.lastDrinkTimestamp else {
            return windowStart
        }

        let isSameLogicalDay = input.dayCalendar.day(for: lastDrink) == today
        let isRecent = lastDrink <= input.now && input.now.timeIntervalSince(lastDrink) < intervalSeconds
        guard isSameLogicalDay || isRecent else {
            return windowStart
        }

        return max(lastDrink.addingTimeInterval(intervalSeconds), windowStart)
    }

    private static func messageBody(dayOffset: Int, input: ReminderPlanInput) -> String {
        if dayOffset == 0 {
            let remaining = max(0, input.todayTargetML - input.todayTotalML)
            if remaining > 0 {
                let formatted = input.unit.format(milliliters: remaining)
                return String(localized: "\(formatted) to go")
            }
        }
        return String(localized: "Time to hydrate")
    }

    private static func windowBounds(
        for day: HydrationDay,
        startMinutes: Int,
        endMinutes: Int,
        calendar: Calendar
    ) -> (start: Date, end: Date)? {
        guard let start = date(for: day, minutesFromMidnight: startMinutes, calendar: calendar),
              let end = date(for: day, minutesFromMidnight: endMinutes, calendar: calendar),
              end >= start
        else {
            return nil
        }
        return (start, end)
    }

    private static func date(
        for day: HydrationDay,
        minutesFromMidnight: Int,
        calendar: Calendar
    ) -> Date? {
        let anchor = calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        ) ?? day.canonicalUTCDate
        let midnight = calendar.startOfDay(for: anchor)
        return calendar.date(
            bySettingHour: minutesFromMidnight / 60,
            minute: minutesFromMidnight % 60,
            second: 0,
            of: midnight,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first
        )
    }
}
