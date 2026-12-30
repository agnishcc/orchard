import Foundation

enum ShortDuration {
    /// Such as "45m", "2h 10m" or "3d 4h".
    static func format(_ interval: TimeInterval) -> String {
        let minutes = Int(max(0, interval) / 60)
        let hours = minutes / 60
        if minutes < 1 { return String(localized: "under 1m") }
        if hours < 1 { return String(localized: "\(minutes)m") }
        if hours < 24 { return String(localized: "\(hours)h \(minutes % 60)m") }
        return String(localized: "\(hours / 24)d \(hours % 24)h")
    }
}
