import Foundation
import SwiftData

@Model
final class TargetChange {
    /// Canonical UTC date for the logical day this target takes effect from.
    var effectiveFrom: Date
    /// Monotonic `YYYYMMDD` key matching `HydrationDay.dayKey` for timezone-safe SwiftData queries.
    var effectiveDayKey: Int
    var targetML: Int

    var effectiveDay: HydrationDay {
        HydrationDay(dayKey: effectiveDayKey)
    }

    init(effectiveFrom day: HydrationDay, targetML: Int) {
        self.effectiveFrom = day.canonicalUTCDate
        self.effectiveDayKey = day.dayKey
        self.targetML = targetML
    }
}
