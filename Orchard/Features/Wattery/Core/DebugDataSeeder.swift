#if DEBUG
import Foundation
import SwiftData

enum DebugDataSeeder {
    private struct DeterministicGenerator: RandomNumberGenerator {
        private var state: UInt64

        init(seed: UInt64 = 0x5741_5454_4552_5931) {
            self.state = seed
        }

        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state
        }
    }

    /// Clears existing drink entries and target changes, then inserts ~2 years (730 days) of synthetic data.
    /// Returns the number of inserted `DrinkEntry` records.
    @MainActor
    @discardableResult
    static func seedTwoYears(
        using hydrationService: HydrationService,
        days: Int = 730,
        now: Date = .now
    ) throws -> Int {
        let context = hydrationService.context
        let dayCal = hydrationService.dayCalendar
        let today = dayCal.today(now: now)
        let firstDay = dayCal.addingDays(-(days - 1), to: today)

        try deleteAllDrinkAndTargetRecords(in: context)

        let presets = (try? context.fetch(FetchDescriptor<Preset>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let primaryPreset = presets.first
        let secondaryPreset = presets.dropFirst().first ?? presets.first

        // Historical target progression across the 2-year span.
        let targetChanges: [(HydrationDay, Int)] = [
            (firstDay, 2000),
            (dayCal.addingDays(-(days / 2), to: today), 2250),
            (dayCal.addingDays(-90, to: today), 2500),
        ]
        for (day, targetML) in targetChanges where day <= today {
            context.insert(TargetChange(effectiveFrom: day, targetML: targetML))
        }

        var rng = DeterministicGenerator()
        var insertedCount = 0

        for offset in stride(from: days - 1, through: 0, by: -1) {
            let day = dayCal.addingDays(-offset, to: today)
            let interval = dayCal.interval(for: day)

            // Leave ~6% of days empty so gaps and streak breaks show up naturally.
            let dayRoll = Int.random(in: 0..<100, using: &rng)
            if dayRoll < 6 && offset > 0 {
                continue
            }

            let drinksCount = Int.random(in: 4...8, using: &rng)
            let spanSeconds = max(3600, min(interval.duration - 1800, 15 * 3600))
            let startOffsetSeconds: TimeInterval = Double(Int.random(in: 2...4, using: &rng)) * 3600

            for slot in 0..<drinksCount {
                let fraction = Double(slot) / Double(max(1, drinksCount - 1))
                let jitter = Double(Int.random(in: -900...900, using: &rng))
                let timestamp = interval.start.addingTimeInterval(
                    max(60, startOffsetSeconds + fraction * spanSeconds + jitter)
                )

                guard timestamp < interval.end else { continue }
                if day == today && timestamp > now {
                    continue
                }

                let choice = Int.random(in: 0..<10, using: &rng)
                let amountML: Int
                let presetName: String?
                let presetID: UUID?

                if choice < 5, let primaryPreset {
                    amountML = primaryPreset.amountML
                    presetName = primaryPreset.name
                    presetID = primaryPreset.id
                } else if choice < 8, let secondaryPreset {
                    amountML = secondaryPreset.amountML
                    presetName = secondaryPreset.name
                    presetID = secondaryPreset.id
                } else if choice < 5 {
                    amountML = 250
                    presetName = "Glass"
                    presetID = nil
                } else if choice < 8 {
                    amountML = 500
                    presetName = "Bottle"
                    presetID = nil
                } else {
                    amountML = [200, 300, 350, 400].randomElement(using: &rng) ?? 300
                    presetName = nil
                    presetID = nil
                }

                context.insert(
                    DrinkEntry(
                        timestamp: timestamp,
                        amountML: amountML,
                        presetName: presetName,
                        presetID: presetID,
                        source: .app
                    )
                )
                insertedCount += 1
            }
        }

        try context.save()
        hydrationService.notifyDataChanged()
        return insertedCount
    }

    @MainActor
    static func clearAllDrinkData(using hydrationService: HydrationService) throws {
        try deleteAllDrinkAndTargetRecords(in: hydrationService.context)
        try hydrationService.context.save()
        hydrationService.notifyDataChanged()
    }

    @MainActor
    private static func deleteAllDrinkAndTargetRecords(in context: ModelContext) throws {
        let entries = try context.fetch(FetchDescriptor<DrinkEntry>())
        for entry in entries {
            context.delete(entry)
        }
        let targets = try context.fetch(FetchDescriptor<TargetChange>())
        for target in targets {
            context.delete(target)
        }
    }
}
#endif
