import Foundation

/// How far back the Cost and Tokens tabs look.
enum AIUsagePeriod: Int, CaseIterable, Identifiable, Sendable {
    case day = 1
    case week = 7
    case month = 30
    case quarter = 90

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .day: String(localized: "1 Day")
        case .week: String(localized: "7 Days")
        case .month: String(localized: "30 Days")
        case .quarter: String(localized: "90 Days")
        }
    }

    /// What the period is compared with, such as "$215 in the 7 days before".
    func before(_ amount: String) -> String {
        self == .day
            ? String(localized: "\(amount) the day before")
            : String(localized: "\(amount) in the \(rawValue) days before")
    }

    /// The last 24 hours, or that many days on this calendar with today as the last.
    func interval(now: Date, calendar: Calendar) -> DateInterval {
        let start = self == .day
            ? now.addingTimeInterval(-86_400)
            : Self.day(-(rawValue - 1), from: now, calendar)
        return DateInterval(start: min(start, now), end: now)
    }

    /// The period before, cut off at the same time of day so the two compare fairly.
    func previousInterval(now: Date, calendar: Calendar) -> DateInterval {
        let start = interval(now: now, calendar: calendar).start
        // The server includes the hour an interval ends on, which belongs to the later period.
        let end = min(calendar.date(byAdding: .day, value: -rawValue, to: now) ?? start, start)
            .addingTimeInterval(-1)
        let previousStart = calendar.date(byAdding: .day, value: -rawValue, to: start) ?? end
        return DateInterval(start: min(previousStart, end), end: end)
    }

    /// The hours, days or weeks to draw a bar for, oldest first. None is left out, so a gap shows as one.
    func slots(now: Date, calendar: Calendar) -> [DateInterval] {
        switch self {
        case .day:
            // The server counts by UTC hour, which isn't on the hour everywhere.
            let hour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
            return (0..<24).reversed().map {
                DateInterval(start: Date(timeIntervalSince1970: hour - Double($0) * 3_600), duration: 3_600)
            }
        case .week, .month:
            return (0..<rawValue).reversed().map {
                Self.slot(from: -$0, days: 1, now, calendar)
            }
        case .quarter:
            // Weeks end today. The first is a day short, as 90 days isn't a whole number of them.
            return stride(from: 84, through: 0, by: -7).map {
                Self.slot(from: -($0 + 6), days: 7, now, calendar)
            }
        }
    }

    private static func slot(from offset: Int, days: Int, _ now: Date, _ calendar: Calendar) -> DateInterval {
        let start = day(offset, from: now, calendar)
        return DateInterval(start: start, end: max(day(offset + days, from: now, calendar), start))
    }

    private static func day(_ offset: Int, from now: Date, _ calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: offset, to: today) ?? today
    }
}

struct AIUsageTotals: Decodable, Equatable, Sendable {
    var inputTokens: Int64 = 0
    var outputTokens: Int64 = 0
    var cacheReadTokens: Int64 = 0
    var cacheWriteTokens: Int64 = 0
    var totalTokens: Int64 = 0
    var turns: Int64 = 0
    var sessions: Int64 = 0
    /// What this would cost at API list prices. The server counts a model it has no price for as 0.
    var estimatedCostUsd: Double = 0
    /// The share of input read from a cache, from 0 to 1.
    var cacheHitRate: Double = 0

    var costPerMillionTokens: Double? {
        totalTokens > 0 && estimatedCostUsd > 0 ? estimatedCostUsd / Double(totalTokens) * 1_000_000 : nil
    }
}

/// What a chart or list adds up.
enum AIUsageMeasure: Sendable {
    case cost
    case tokens

    func value(_ totals: AIUsageTotals) -> Double {
        switch self {
        case .cost: totals.estimatedCostUsd
        case .tokens: Double(totals.totalTokens)
        }
    }

    func text(_ value: Double) -> String {
        switch self {
        case .cost: AIUsageAmount.dollars(value)
        case .tokens: AIUsageAmount.count(Int64(value))
        }
    }

    /// For a chart's axis, where round numbers don't need cents.
    func axisText(_ value: Double) -> String {
        switch self {
        case .cost: "$" + value.formatted(.number.precision(.fractionLength(0...2)))
        case .tokens: AIUsageAmount.count(Int64(value))
        }
    }

    func text(_ totals: AIUsageTotals) -> String {
        self == .cost && totals.estimatedCostUsd == 0 && totals.totalTokens > 0
            ? String(localized: "No price")
            : text(value(totals))
    }
}

enum AIUsageAmount {
    /// Such as "$1,204", "$4.20" or "<$0.01".
    static func dollars(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "$0" }
        if value < 0.01 { return "<$0.01" }
        let digits = value >= 99.995 ? 0 : 2
        return "$" + value.formatted(.number.precision(.fractionLength(digits)))
    }

    /// Such as "1.12B", "468M" or "8,231". The system's short form uses lakh and crore in India,
    /// which nobody counts tokens in.
    static func count(_ value: Int64) -> String {
        let amount = Double(max(value, 0))
        guard amount >= 9_999.5 else { return max(value, 0).formatted() }
        let (unit, suffix) = [(1e9, "B"), (1e6, "M"), (1e3, "K")].first { amount >= $0.0 * 0.9995 } ?? (1, "")
        let scaled = amount / unit
        let digits = scaled >= 99.95 ? 0 : scaled >= 9.995 ? 1 : 2
        return scaled.formatted(.number.precision(.fractionLength(0...digits))) + suffix
    }

    /// How much more or less than before, such as "+125%". Nil when there's nothing to compare with.
    static func change(from before: Double, to now: Double) -> String? {
        guard before > 0, now.isFinite else { return nil }
        let percent = ((now - before) / before * 100).rounded()
        let sign = percent > 0 ? "+" : percent < 0 ? "−" : ""
        return sign + abs(percent).formatted(.number.precision(.fractionLength(0))) + "%"
    }
}

/// Names for the IDs the server uses. One not listed is tidied up and shown as it is.
enum AIUsageName {
    private static let known = [
        "claude": "Claude", "codex": "Codex", "gemini": "Gemini", "minimax": "MiniMax",
        "opencode": "OpenCode", "opencode-go": "OpenCode Go", "openrouter": "OpenRouter",
        "github-copilot": "GitHub Copilot",
    ]

    static func provider(_ id: String) -> String {
        known[id] ?? tidy(id)
    }

    /// The program that used the tokens. Claude's is a different thing from the provider.
    static func tool(_ id: String) -> String {
        id == "claude" ? "Claude Code" : provider(id)
    }

    /// A tool's profile, such as "Research" for "bot:research".
    static func profile(_ agent: String) -> String {
        guard let colon = agent.firstIndex(of: ":") else { return String(localized: "Default") }
        return tidy(String(agent[agent.index(after: colon)...]))
    }

    private static func tidy(_ id: String) -> String {
        id.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

/// One provider, model, tool or machine's part of the total.
struct AIUsageShare: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let totals: AIUsageTotals

    static func sorted(_ shares: [AIUsageShare], by measure: AIUsageMeasure) -> [AIUsageShare] {
        shares.sorted {
            let (first, second) = (measure.value($0.totals), measure.value($1.totals))
            if first != second { return first > second }
            if $0.totals.totalTokens != $1.totals.totalTokens { return $0.totals.totalTokens > $1.totals.totalTokens }
            return $0.id < $1.id
        }
    }
}

struct AIUsageSummary: Decodable, Equatable, Sendable {
    struct Provider: Decodable, Equatable, Sendable {
        let provider: String
        let totals: AIUsageTotals
    }

    struct Model: Decodable, Equatable, Sendable {
        let model: String
        let totals: AIUsageTotals
    }

    struct Harness: Decodable, Equatable, Sendable {
        let harness: String
        let totals: AIUsageTotals
    }

    struct Machine: Decodable, Equatable, Sendable {
        let machineId: String
        let totals: AIUsageTotals
    }

    struct Agent: Decodable, Equatable, Sendable {
        let agent: String
        let totals: AIUsageTotals
    }

    let totals: AIUsageTotals
    let byProvider: [Provider]
    let byModel: [Model]
    let byHarness: [Harness]
    let byMachine: [Machine]
    let byAgent: [Agent]

    var providers: [AIUsageShare] {
        byProvider.map { AIUsageShare(id: $0.provider, name: AIUsageName.provider($0.provider), totals: $0.totals) }
    }

    var models: [AIUsageShare] {
        byModel.map { AIUsageShare(id: $0.model, name: $0.model, totals: $0.totals) }
    }

    var tools: [AIUsageShare] {
        byHarness.map { AIUsageShare(id: $0.harness, name: AIUsageName.tool($0.harness), totals: $0.totals) }
    }

    var machines: [AIUsageShare] {
        byMachine.map { AIUsageShare(id: $0.machineId, name: $0.machineId, totals: $0.totals) }
    }

    /// A tool's profiles, or none if it has only one.
    func profiles(of tool: String) -> [AIUsageShare] {
        let agents = byAgent.filter { $0.agent == tool || $0.agent.hasPrefix(tool + ":") }
        guard agents.count > 1 else { return [] }
        return agents.map { AIUsageShare(id: $0.agent, name: AIUsageName.profile($0.agent), totals: $0.totals) }
    }
}

/// What one provider used in one hour.
struct AIUsageHour: Decodable, Equatable, Sendable {
    let bucket: String
    let group: String?
    let totals: AIUsageTotals

    var date: Date? { AIUsageTime.date(bucket) }
}

struct AIUsageHours: Decodable, Equatable, Sendable {
    let points: [AIUsageHour]
}

struct AIUsageSession: Decodable, Equatable, Identifiable, Sendable {
    let machineId: String
    let agent: String
    let sessionId: String
    let title: String?
    let lastActiveAt: String
    let models: [String]
    let totals: AIUsageTotals

    var id: String { "\(machineId)/\(agent)/\(sessionId)" }
    var lastActiveDate: Date? { AIUsageTime.date(lastActiveAt) }

    /// Such as "Claude Code", or "Bot · Research" for a tool with profiles.
    var toolName: String {
        let parts = agent.split(separator: ":", maxSplits: 1)
        let tool = AIUsageName.tool(String(parts.first ?? ""))
        return parts.count > 1 ? "\(tool) · \(AIUsageName.profile(agent))" : tool
    }

    var displayTitle: String {
        guard let title, !title.isEmpty else { return toolName }
        return title
    }
}

struct AIUsageSessions: Decodable, Equatable, Sendable {
    let sessions: [AIUsageSession]
}

/// A computer that sends its usage to the server.
struct AIUsageMachine: Decodable, Equatable, Identifiable, Sendable {
    let machineId: String
    let lastSyncAt: String
    let lastError: String?

    var id: String { machineId }
    var lastSyncDate: Date? { AIUsageTime.date(lastSyncAt) }
    var problem: String? { lastError.flatMap { $0.isEmpty ? nil : $0 } }
}

struct AIUsageMachines: Decodable, Equatable, Sendable {
    let hosts: [AIUsageMachine]
}

/// Part of a bar: one provider's amount in one slot.
struct AIUsageBar: Equatable, Identifiable, Sendable {
    static let other = "other"

    let slot: Date
    let series: String
    let value: Double

    var id: String { "\(slot.timeIntervalSince1970)/\(series)" }
}

/// Turns in one hour of the week.
struct AIUsageBusyHour: Equatable, Identifiable, Sendable {
    /// From 1, for Sunday, as `Calendar` counts them.
    let weekday: Int
    let hour: Int
    let turns: Int64

    var id: Int { weekday * 24 + hour }
}

/// Everything the Cost and Tokens tabs show for one period.
struct AIUsageStats: Equatable, Sendable {
    let period: AIUsagePeriod
    let interval: DateInterval
    let slots: [DateInterval]
    let summary: AIUsageSummary
    let previous: AIUsageTotals
    let hours: [AIUsageHour]
    let sessions: [AIUsageSession]
    let machines: [AIUsageMachine]

    /// Days so far, counting today as the part of it that has passed.
    var days: Double { interval.duration / 86_400 }

    /// The parts of every bar, stacked in `order`. A provider that isn't in it counts as `AIUsageBar.other`.
    ///
    /// Built from hours, because the server's days are UTC and would put an evening on the wrong date.
    func bars(_ measure: AIUsageMeasure, order: [String]) -> [AIUsageBar] {
        var values: [Date: [String: Double]] = [:]
        for hour in hours {
            guard let date = hour.date, let slot = slots.last(where: { $0.start <= date }), date < slot.end else { continue }
            let series = hour.group.flatMap { order.contains($0) ? $0 : nil } ?? AIUsageBar.other
            values[slot.start, default: [:]][series, default: 0] += measure.value(hour.totals)
        }
        return slots.flatMap { slot in
            (order + [AIUsageBar.other]).compactMap { series in
                guard let value = values[slot.start]?[series], value > 0 else { return nil }
                return AIUsageBar(slot: slot.start, series: series, value: value)
            }
        }
    }

    /// All 168 hours of the week, from the calendar's first weekday.
    func busyHours(calendar: Calendar) -> [AIUsageBusyHour] {
        var turns: [Int: Int64] = [:]
        for hour in hours {
            guard let date = hour.date else { continue }
            let parts = calendar.dateComponents([.weekday, .hour], from: date)
            turns[(parts.weekday ?? 1) * 24 + (parts.hour ?? 0), default: 0] += hour.totals.turns
        }
        return (0..<7).flatMap { offset in
            let weekday = (calendar.firstWeekday - 1 + offset) % 7 + 1
            return (0..<24).map {
                AIUsageBusyHour(weekday: weekday, hour: $0, turns: turns[weekday * 24 + $0] ?? 0)
            }
        }
    }
}
