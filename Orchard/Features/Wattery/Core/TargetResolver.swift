import Foundation
import SwiftData

enum TargetResolver {
    static let defaultTargetML = 2000

    /// Resolves the target for `day` from an in-memory list of `TargetChange` records.
    static func target(
        for day: HydrationDay,
        changes: [TargetChange],
        defaultTargetML: Int = defaultTargetML
    ) -> Int {
        let matching = changes
            .filter { $0.effectiveDay <= day }
            .max { $0.effectiveDay < $1.effectiveDay }
        return matching?.targetML ?? defaultTargetML
    }

    /// Resolves the target for `day` as the latest `TargetChange` with `effectiveFrom <= day`.
    @MainActor
    static func target(
        for day: HydrationDay,
        in context: ModelContext,
        defaultTargetML: Int = defaultTargetML
    ) throws -> Int {
        let key = day.dayKey
        var descriptor = FetchDescriptor<TargetChange>(
            predicate: #Predicate { $0.effectiveDayKey <= key },
            sortBy: [SortDescriptor(\.effectiveDayKey, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.targetML ?? defaultTargetML
    }

    /// Resolves today's target using `calendar`.
    @MainActor
    static func currentTarget(
        calendar: DayCalendar = DayCalendar(),
        now: Date = .now,
        in context: ModelContext,
        defaultTargetML: Int = defaultTargetML
    ) throws -> Int {
        try target(for: calendar.today(now: now), in: context, defaultTargetML: defaultTargetML)
    }

    /// Sets the target effective from `day`, updating an existing record for `day` or inserting a new one.
    @MainActor
    static func setTarget(
        _ targetML: Int,
        effectiveFrom day: HydrationDay,
        in context: ModelContext
    ) throws {
        let key = day.dayKey
        let descriptor = FetchDescriptor<TargetChange>(
            predicate: #Predicate { $0.effectiveDayKey == key }
        )
        let existing = try context.fetch(descriptor)
        if let first = existing.first {
            first.targetML = targetML
            for duplicate in existing.dropFirst() {
                context.delete(duplicate)
            }
        } else {
            context.insert(TargetChange(effectiveFrom: day, targetML: targetML))
        }
        try context.save()
    }

    /// Sets the target effective from today, leaving past days' targets intact.
    @MainActor
    static func setTargetForToday(
        _ targetML: Int,
        calendar: DayCalendar = DayCalendar(),
        now: Date = .now,
        in context: ModelContext
    ) throws {
        try setTarget(targetML, effectiveFrom: calendar.today(now: now), in: context)
    }
}
