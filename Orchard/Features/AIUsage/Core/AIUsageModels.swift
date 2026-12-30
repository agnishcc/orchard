import Foundation

struct AIUsageConnection: Equatable, Sendable {
    let baseURL: URL
    let apiToken: String

    var displayHost: String {
        let host = baseURL.host ?? baseURL.absoluteString
        return baseURL.port.map { "\(host):\($0)" } ?? host
    }
}

struct AIUsageAuth: Decodable, Equatable, Sendable {
    static let read = "usage:read"
    static let refresh = "usage:refresh"

    let scopes: [String]
}

/// One limit, such as a 5-hour session or a weekly quota.
struct AIUsageWindow: Decodable, Equatable, Sendable {
    let label: String
    let usedPercent: Double
    let resetsAt: String?

    var resetDate: Date? { resetsAt.flatMap(AIUsageTime.date) }
}

/// The latest reading for one provider.
struct AIUsageProvider: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let account: String?
    let plan: String?
    let windows: [AIUsageWindow]
    /// Empty if the server has never read this provider.
    let checkedAt: String?
    let error: String?
    /// The server couldn't read it last time, so `windows` is from an earlier reading.
    let stale: Bool

    var checkedDate: Date? { checkedAt.flatMap(AIUsageTime.date) }

    /// Such as "Max · me@example.com".
    var subtitle: String {
        [plan.map { $0.prefix(1).uppercased() + $0.dropFirst() }, account]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    var problem: String? {
        if let error, !error.isEmpty { return error }
        return stale ? String(localized: "The last check failed. These numbers are from before it.") : nil
    }
}

struct AIUsageReport: Decodable, Equatable, Sendable {
    let updatedAt: String?
    let nextRefreshAt: String?
    let refreshInFlight: Bool
    let providers: [AIUsageProvider]

    var updatedDate: Date? { updatedAt.flatMap(AIUsageTime.date) }
    var nextRefreshDate: Date? { nextRefreshAt.flatMap(AIUsageTime.date) }
}

struct AIUsagePoint: Decodable, Equatable, Identifiable, Sendable {
    let id: Int64
    let windowLabel: String
    let usedPercent: Double
    let recordedAt: String
}

struct AIUsageHistoryPage: Decodable, Equatable, Sendable {
    let points: [AIUsagePoint]
}

enum AIUsageRange: String, CaseIterable, Identifiable, Sendable {
    case day
    case week
    case month

    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: String(localized: "24 Hours")
        case .week: String(localized: "7 Days")
        case .month: String(localized: "30 Days")
        }
    }

    var duration: TimeInterval {
        switch self {
        case .day: 86_400
        case .week: 7 * 86_400
        case .month: 30 * 86_400
        }
    }
}

/// One limit's readings over time, oldest first.
struct AIUsageSeries: Equatable, Identifiable, Sendable {
    struct Sample: Equatable, Identifiable, Sendable {
        let id: Int64
        let date: Date
        let usedPercent: Double
    }

    let label: String
    var samples: [Sample]

    var id: String { label }
    var latest: Double { samples.last?.usedPercent ?? 0 }
    var peak: Double { samples.map(\.usedPercent).max() ?? 0 }

    /// Groups points by limit, in the order each first appears.
    static func group(_ points: [AIUsagePoint]) -> [AIUsageSeries] {
        var series: [AIUsageSeries] = []
        var indexes: [String: Int] = [:]
        for point in points {
            guard let date = AIUsageTime.date(point.recordedAt) else { continue }
            let sample = Sample(id: point.id, date: date, usedPercent: point.usedPercent)
            if let index = indexes[point.windowLabel] {
                series[index].samples.append(sample)
            } else {
                indexes[point.windowLabel] = series.count
                series.append(AIUsageSeries(label: point.windowLabel, samples: [sample]))
            }
        }
        return series
    }
}

enum AIUsageTime {
    /// Reads an RFC 3339 time. The server writes nanoseconds, which the system
    /// parser doesn't take, so fractions of a second are dropped.
    static func date(_ text: String) -> Date? {
        let whole = text.replacing(/\.\d+/, with: "")
        return try? Date(whole, strategy: .iso8601)
    }

    static func text(_ date: Date) -> String {
        date.formatted(.iso8601)
    }
}

enum AIUsagePercent {
    enum Level: Equatable, Sendable {
        case normal
        case high
        case critical
    }

    static func level(used: Double) -> Level {
        if used >= 90 { return .critical }
        return used >= 70 ? .high : .normal
    }

    /// The number to show, as used or as left.
    static func shown(used: Double, showsRemaining: Bool) -> Double {
        let clamped = used.isFinite ? min(max(used, 0), 100) : 0
        return showsRemaining ? 100 - clamped : clamped
    }

    /// Such as "42%", never rounding a small use to 0 or a nearly full limit to 100.
    static func text(_ percent: Double) -> String {
        if percent > 0, percent < 1 { return "<1%" }
        if percent > 99, percent < 100 { return "99%" }
        return "\(Int(percent.rounded()))%"
    }
}
