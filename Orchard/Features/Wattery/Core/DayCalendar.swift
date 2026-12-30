import Foundation

/// A calendar-day value (year, month, day) independent of time zone or day-start hour.
struct HydrationDay: Codable, Hashable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(dayKey: Int) {
        self.year = dayKey / 10_000
        self.month = (dayKey / 100) % 100
        self.day = dayKey % 100
    }

    /// Monotonic integer encoding (`YYYYMMDD`) suitable for SwiftData predicates and sorting.
    var dayKey: Int {
        year * 10_000 + month * 100 + day
    }

    var dateComponents: DateComponents {
        DateComponents(year: year, month: month, day: day)
    }

    /// Canonical UTC midnight for storage compatibility when a `Date` column is needed.
    var canonicalUTCDate: Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        return utc.date(from: dateComponents) ?? Date(timeIntervalSince1970: 0)
    }

    static func < (lhs: HydrationDay, rhs: HydrationDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

/// Maps instants to logical hydration days using a configurable day-start hour (0...6).
struct DayCalendar: Sendable {
    static let validStartHourRange = 0...6

    let dayStartHour: Int
    let calendar: Calendar

    init(dayStartHour: Int = 0, calendar: Calendar = .current) {
        self.dayStartHour = min(max(dayStartHour, Self.validStartHourRange.lowerBound), Self.validStartHourRange.upperBound)
        self.calendar = calendar
    }

    /// Returns the logical hydration day containing `date`.
    func day(for date: Date) -> HydrationDay {
        let civilDay = civilHydrationDay(for: date)
        let candidateStart = startOfDay(for: civilDay)

        if date < candidateStart {
            return addingDays(-1, to: civilDay)
        }

        let nextDay = addingDays(1, to: civilDay)
        if date >= startOfDay(for: nextDay) {
            return nextDay
        }
        return civilDay
    }

    /// Returns the half-open time interval `[start, nextStart)` for `day`.
    func interval(for day: HydrationDay) -> DateInterval {
        let start = startOfDay(for: day)
        let end = startOfDay(for: addingDays(1, to: day))
        return DateInterval(start: start, end: max(start, end))
    }

    /// Returns today's logical hydration day for `now`.
    func today(now: Date = .now) -> HydrationDay {
        day(for: now)
    }

    /// Returns all logical hydration days intersecting `dateInterval`, ordered chronologically.
    func days(in dateInterval: DateInterval) -> [HydrationDay] {
        let first = day(for: dateInterval.start)
        guard dateInterval.duration > 0 else {
            return [first]
        }

        var result: [HydrationDay] = []
        var current = first
        while interval(for: current).start < dateInterval.end {
            result.append(current)
            current = addingDays(1, to: current)
        }
        return result
    }

    /// Shifts `day` by `offset` calendar days.
    func addingDays(_ offset: Int, to day: HydrationDay) -> HydrationDay {
        let anchor = calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        ) ?? day.canonicalUTCDate
        let shifted = calendar.date(byAdding: DateComponents(day: offset), to: anchor) ?? anchor
        return civilHydrationDay(for: shifted)
    }

    /// Resolves the exact instant `day` starts, handling DST gaps and repeated hours.
    func startOfDay(for day: HydrationDay) -> Date {
        let anchor = calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        ) ?? day.canonicalUTCDate
        let midnight = calendar.startOfDay(for: anchor)
        guard dayStartHour > 0 else {
            return midnight
        }
        return calendar.date(
            bySettingHour: dayStartHour,
            minute: 0,
            second: 0,
            of: midnight,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first
        ) ?? midnight
    }

    private func civilHydrationDay(for date: Date) -> HydrationDay {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return HydrationDay(
            year: components.year ?? 1970,
            month: components.month ?? 1,
            day: components.day ?? 1
        )
    }
}
