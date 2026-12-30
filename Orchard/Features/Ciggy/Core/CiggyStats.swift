import Foundation

/// Counts and spending by local day and calendar week, up to `now`.
struct CiggyStats: Equatable, Sendable {
    struct Bucket: Equatable, Identifiable, Sendable {
        let start: Date
        var count = 0
        /// Priced entries only.
        var spentPaise: Int64 = 0

        var id: Date { start }
    }

    /// The last 7 days, ending today.
    let days: [Bucket]
    /// The last 8 calendar weeks, ending with this one.
    let weeks: [Bucket]
    let lastSmokedAt: Date?
    /// Over the last 7 full days, or since the first entry if that is more recent.
    /// Nil until there has been one full day.
    let dailyAverage: Double?

    var today: Bucket { days[days.count - 1] }
    var yesterday: Bucket { days[days.count - 2] }
    var thisWeek: Bucket { weeks[weeks.count - 1] }
    var lastWeek: Bucket { weeks[weeks.count - 2] }

    init(entries: [CiggyEntry], now: Date = .now, calendar: Calendar = .current) {
        let past = entries.filter { $0.smokedAt <= now }
        let today = calendar.startOfDay(for: now)

        func day(_ offset: Int) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: today) ?? today)
        }
        func week(of date: Date) -> Date {
            calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        }

        var byDay: [Date: Bucket] = [:]
        var byWeek: [Date: Bucket] = [:]
        let weekStarts = (-7...0).map { offset in
            week(of: calendar.date(byAdding: .weekOfYear, value: offset, to: today) ?? today)
        }
        for entry in past where entry.smokedAt >= weekStarts[0] {
            let price = entry.pricePaise ?? 0
            let dayStart = calendar.startOfDay(for: entry.smokedAt)
            let weekStart = week(of: entry.smokedAt)
            byDay[dayStart, default: Bucket(start: dayStart)].count += 1
            byDay[dayStart]?.spentPaise += price
            byWeek[weekStart, default: Bucket(start: weekStart)].count += 1
            byWeek[weekStart]?.spentPaise += price
        }

        days = (-6...0).map { offset in
            let start = day(offset)
            return byDay[start] ?? Bucket(start: start)
        }
        weeks = weekStarts.map { byWeek[$0] ?? Bucket(start: $0) }
        lastSmokedAt = past.map(\.smokedAt).max()

        if let first = past.map(\.smokedAt).min() {
            let firstDay = calendar.startOfDay(for: first)
            let fullDays = (-7 ... -1).map(day).filter { $0 >= firstDay }
            let total = fullDays.reduce(0) { $0 + (byDay[$1]?.count ?? 0) }
            dailyAverage = fullDays.isEmpty ? nil : Double(total) / Double(fullDays.count)
        } else {
            dailyAverage = nil
        }
    }
}

/// One day of the activity log.
struct CiggyDaySection: Equatable, Identifiable, Sendable {
    struct Row: Equatable, Identifiable, Sendable {
        let entry: CiggyEntry
        /// Time since the one before it.
        let gap: TimeInterval?

        var id: UUID { entry.id }
    }

    let day: Date
    var rows: [Row] = []

    var id: Date { day }

    var spentPaise: Int64 {
        rows.reduce(0) { $0 + ($1.entry.pricePaise ?? 0) }
    }

    /// Groups entries that are already newest first.
    static func sections(for entries: [CiggyEntry], calendar: Calendar = .current) -> [CiggyDaySection] {
        var sections: [CiggyDaySection] = []
        for (index, entry) in entries.enumerated() {
            let day = calendar.startOfDay(for: entry.smokedAt)
            if sections.last?.day != day {
                sections.append(CiggyDaySection(day: day))
            }
            let previous = index + 1 < entries.count ? entries[index + 1] : nil
            sections[sections.count - 1].rows.append(
                Row(entry: entry, gap: previous.map { entry.smokedAt.timeIntervalSince($0.smokedAt) })
            )
        }
        return sections
    }
}

enum CiggyFormat {
    static func count(_ count: Int) -> String {
        count == 1 ? String(localized: "1 cigarette") : String(localized: "\(count) cigarettes")
    }
}
