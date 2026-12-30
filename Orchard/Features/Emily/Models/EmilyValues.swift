import Foundation

enum EmilyAddress {
    /// Accepts a full `http(s)://` address or a bare host, which gets `https://`.
    static func parse(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        components.scheme = scheme
        while components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        components.query = nil
        components.fragment = nil
        return components.url
    }
}

struct EmilyConnection: Equatable, Sendable {
    let baseURL: URL
    let apiToken: String

    var displayHost: String {
        let host = baseURL.host ?? baseURL.absoluteString
        return baseURL.port.map { "\(host):\($0)" } ?? host
    }
}

/// A calendar month, sent and received as `YYYY-MM`.
struct EmilyMonth: Hashable, Comparable, Codable, Sendable {
    /// The years the server accepts.
    static let years = 1970...2100

    let year: Int
    let month: Int

    init?(year: Int, month: Int) {
        guard Self.years.contains(year), (1...12).contains(month) else { return nil }
        self.year = year
        self.month = month
    }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]) else {
            return nil
        }
        self.init(year: year, month: month)
    }

    /// The month of a `YYYY-MM-DD` day.
    init?(day: String) {
        self.init(rawValue: String(day.prefix(7)))
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let parsed = EmilyMonth(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected YYYY-MM")
        }
        self = parsed
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var rawValue: String {
        String(format: "%04d-%02d", year, month)
    }

    static func < (lhs: EmilyMonth, rhs: EmilyMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    /// Such as "March 2027".
    var fullLabel: String {
        "\(Self.gregorian.monthSymbols[month - 1]) \(year)"
    }

    /// Such as "Mar 27", for tight spaces.
    var compactLabel: String {
        "\(Self.gregorian.shortMonthSymbols[month - 1]) \(String(format: "%02d", year % 100))"
    }

    static var monthNames: [String] {
        gregorian.monthSymbols
    }

    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        return calendar
    }
}

/// Days are kept as the server's `YYYY-MM-DD` text, so a time zone can't shift them.
enum EmilyDay {
    /// The server works out "today" in this time zone.
    private static let serverTimeZone = TimeZone(identifier: "Asia/Kolkata") ?? .current

    /// Used only when the server hasn't said what day it is.
    static func serverToday(now: Date = .now) -> String {
        string(from: now, timeZone: serverTimeZone)
    }

    /// The day a date picker shows for `date`.
    static func string(from date: Date, timeZone: TimeZone = .current) -> String {
        let parts = calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Noon on that day, for a date picker.
    static func date(from day: String, timeZone: TimeZone = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar(timeZone).date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
        )
    }

    static func label(_ day: String) -> String {
        date(from: day)?.formatted(date: .abbreviated, time: .omitted) ?? day
    }

    /// Reads a server timestamp. Its fraction can have more digits than Foundation reads.
    static func instant(_ timestamp: String) -> Date? {
        let whole = timestamp.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
        return try? Date(whole, strategy: .iso8601)
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// Amounts are whole paise and never pass through floating point.
enum EmilyMoney {
    /// ₹10 crore, the most the server accepts for one amount.
    static let maxPaise: Int64 = 100_000_000_000

    /// Such as "₹1,24,500" or "₹6,658.50".
    static func format(_ paise: Int64) -> String {
        let magnitude = paise.magnitude
        let fraction = Int(magnitude % 100)
        let text = "\(paise < 0 ? "-" : "")₹\(grouped(magnitude / 100))"
        return fraction == 0 ? text : text + String(format: ".%02d", fraction)
    }

    /// Rounded for tight spaces, such as "₹1.2L".
    static func compact(_ paise: Int64) -> String {
        let sign = paise < 0 ? "-" : ""
        let rupees = (paise.magnitude + 50) / 100
        let units: [(size: UInt64, suffix: String)] = [(10_000_000, "Cr"), (100_000, "L"), (1_000, "k")]
        for unit in units where rupees >= unit.size {
            let tenths = (rupees * 10 + unit.size / 2) / unit.size
            let fraction = tenths % 10
            return "\(sign)₹\(tenths / 10)\(fraction == 0 ? "" : ".\(fraction)")\(unit.suffix)"
        }
        return "\(sign)₹\(rupees)"
    }

    /// Reads a typed amount above zero. Nil if it isn't one the server accepts.
    static func parse(_ raw: String, decimalSeparator: Character = localSeparator) -> Int64? {
        guard let paise = hundredths(raw, decimalSeparator: decimalSeparator),
              (1...maxPaise).contains(paise) else { return nil }
        return paise
    }

    /// Reads a typed fee, where zero is fine.
    static func parseFee(_ raw: String, decimalSeparator: Character = localSeparator) -> Int64? {
        guard let paise = hundredths(raw, decimalSeparator: decimalSeparator), paise <= maxPaise else { return nil }
        return paise
    }

    /// Reads a percentage as basis points, so "15.99" is 1599.
    static func parseRate(_ raw: String, decimalSeparator: Character = localSeparator) -> Int? {
        guard let points = hundredths(raw, decimalSeparator: decimalSeparator), points <= 10_000 else { return nil }
        return Int(points)
    }

    /// Text for an amount field, such as "6658.50". Works for basis points too.
    static func editable(_ hundredths: Int64, decimalSeparator: Character = localSeparator) -> String {
        let whole = hundredths / 100
        let fraction = Int(hundredths % 100)
        return fraction == 0 ? "\(whole)" : "\(whole)\(decimalSeparator)\(String(format: "%02d", fraction))"
    }

    static func rateLabel(_ basisPoints: Int) -> String {
        "\(editable(Int64(basisPoints)))%"
    }

    /// The decimal key on the user's number pad.
    static var localSeparator: Character {
        Locale.current.decimalSeparator == "," ? "," : "."
    }

    private static func hundredths(_ raw: String, decimalSeparator: Character) -> Int64? {
        let groupSeparator: Character = decimalSeparator == "," ? "." : ","
        let text = raw.filter { !$0.isWhitespace && $0 != "₹" && $0 != "%" }
        let parts = text.split(separator: decimalSeparator, omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count) else { return nil }

        let groups = parts[0].split(separator: groupSeparator, omittingEmptySubsequences: false)
        // Catches a decimal typed with the wrong key: "6,5" must not become 65.
        guard groups.count == 1 || groups.last?.count == 3 else { return nil }
        let whole = groups.joined()
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        let digits = whole + fraction
        guard !digits.isEmpty, fraction.count <= 2,
              digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int64(digits + String(repeating: "0", count: 2 - fraction.count))
    }

    /// Indian grouping: the last three digits, then pairs.
    private static func grouped(_ value: UInt64) -> String {
        let digits = String(value)
        guard digits.count > 3 else { return digits }
        var rest = digits.dropLast(3)
        var groups = [String(digits.suffix(3))]
        while !rest.isEmpty {
            groups.insert(String(rest.suffix(2)), at: 0)
            rest = rest.dropLast(2)
        }
        return groups.joined(separator: ",")
    }
}
