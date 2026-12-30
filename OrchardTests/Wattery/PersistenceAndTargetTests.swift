import Observation
import os
import SwiftData
import XCTest
@testable import Orchard

@MainActor
final class PersistenceAndTargetTests: XCTestCase {
    private func makeFreshDefaults(named suffix: String = UUID().uuidString) -> (UserDefaults, String) {
        let suiteName = "com.wattery.tests.\(suffix)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    func testInMemoryContainerAndModelPersistence() throws {
        let container = try Persistence.inMemory()
        let context = container.mainContext

        let entry = DrinkEntry(amountML: 350, presetName: "Mug", source: .shortcut)
        let preset = Preset(name: "Tea", amountML: 300, symbolName: "mug.fill", sortOrder: 2, showOnToday: true)
        let day = HydrationDay(year: 2026, month: 12, day: 14)
        let target = TargetChange(effectiveFrom: day, targetML: 2400)

        context.insert(entry)
        context.insert(preset)
        context.insert(target)
        try context.save()

        let entries = try context.fetch(FetchDescriptor<DrinkEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.amountML, 350)
        XCTAssertEqual(entries.first?.source, .shortcut)
        XCTAssertEqual(entries.first?.presetName, "Mug")

        let presets = try context.fetch(FetchDescriptor<Preset>())
        XCTAssertEqual(presets.count, 1)
        XCTAssertEqual(presets.first?.name, "Tea")

        let targets = try context.fetch(FetchDescriptor<TargetChange>())
        XCTAssertEqual(targets.count, 1)
        XCTAssertEqual(targets.first?.effectiveDay, day)
        XCTAssertEqual(targets.first?.targetML, 2400)
    }

    func testDefaultPresetSeedingIsIdempotentAndDoesNotReseedAfterDeletion() throws {
        let container = try Persistence.inMemory()
        let context = container.mainContext
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try Persistence.seedDefaultsIfNeeded(in: context, defaults: defaults)
        var presets = try context.fetch(FetchDescriptor<Preset>(sortBy: [SortDescriptor(\.sortOrder)]))
        XCTAssertEqual(presets.map(\.name), ["Glass", "Bottle"])
        XCTAssertEqual(presets.map(\.amountML), [250, 500])

        // Second call is idempotent
        try Persistence.seedDefaultsIfNeeded(in: context, defaults: defaults)
        presets = try context.fetch(FetchDescriptor<Preset>())
        XCTAssertEqual(presets.count, 2)

        // Delete all presets; calling seeder again must NOT re-seed
        for preset in presets {
            context.delete(preset)
        }
        try context.save()

        try Persistence.seedDefaultsIfNeeded(in: context, defaults: defaults)
        presets = try context.fetch(FetchDescriptor<Preset>())
        XCTAssertEqual(presets.count, 0)
    }

    func testTargetResolverPreservesPastDayTargetsAfterChange() throws {
        let container = try Persistence.inMemory()
        let context = container.mainContext

        let monday = HydrationDay(year: 2026, month: 12, day: 7)
        let tuesday = HydrationDay(year: 2026, month: 12, day: 8)
        let wednesday = HydrationDay(year: 2026, month: 12, day: 9)
        let thursday = HydrationDay(year: 2026, month: 12, day: 10)
        let sundayBefore = HydrationDay(year: 2026, month: 12, day: 6)

        // Fallback before any target change
        XCTAssertEqual(try TargetResolver.target(for: sundayBefore, in: context), TargetResolver.defaultTargetML)

        try TargetResolver.setTarget(2100, effectiveFrom: monday, in: context)
        try TargetResolver.setTarget(2600, effectiveFrom: wednesday, in: context)

        XCTAssertEqual(try TargetResolver.target(for: sundayBefore, in: context), TargetResolver.defaultTargetML)
        XCTAssertEqual(try TargetResolver.target(for: monday, in: context), 2100)
        XCTAssertEqual(try TargetResolver.target(for: tuesday, in: context), 2100)
        XCTAssertEqual(try TargetResolver.target(for: wednesday, in: context), 2600)
        XCTAssertEqual(try TargetResolver.target(for: thursday, in: context), 2600)

        // Changing Wednesday's target again updates Wednesday's record without inserting a duplicate or altering Monday/Tuesday
        try TargetResolver.setTarget(2800, effectiveFrom: wednesday, in: context)
        let allChanges = try context.fetch(FetchDescriptor<TargetChange>())
        XCTAssertEqual(allChanges.count, 2)
        XCTAssertEqual(try TargetResolver.target(for: monday, in: context), 2100)
        XCTAssertEqual(try TargetResolver.target(for: tuesday, in: context), 2100)
        XCTAssertEqual(try TargetResolver.target(for: wednesday, in: context), 2800)
        XCTAssertEqual(try TargetResolver.target(for: thursday, in: context), 2800)
    }

    func testWatterySettingsPersistenceClampingAndObservation() {
        let (defaults, suiteName) = makeFreshDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = WatterySettings(defaults: defaults)
        XCTAssertEqual(store.unit, .ml)
        XCTAssertEqual(store.dayStartHour, 0)
        XCTAssertFalse(store.onboardingCompleted)
        XCTAssertFalse(store.remindersEnabled)
        XCTAssertEqual(store.reminderWindowStartMinutes, 9 * 60)
        XCTAssertEqual(store.reminderWindowEndMinutes, 21 * 60)
        XCTAssertEqual(store.reminderIntervalMinutes, 90)
        XCTAssertTrue(store.pauseRemindersAfterGoal)
        XCTAssertFalse(store.healthEnabled)
        XCTAssertEqual(store.theme, .ocean)

        let observationTriggered = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = store.unit
        } onChange: {
            observationTriggered.withLock { $0 = true }
        }

        store.unit = .flOz
        XCTAssertTrue(observationTriggered.withLock { $0 })

        store.dayStartHour = 10
        XCTAssertEqual(store.dayStartHour, 6)
        store.dayStartHour = -2
        XCTAssertEqual(store.dayStartHour, 0)
        store.dayStartHour = 4

        store.onboardingCompleted = true
        store.remindersEnabled = true
        store.reminderWindowStartMinutes = 8 * 60
        store.reminderWindowEndMinutes = 22 * 60
        store.reminderIntervalMinutes = 60
        store.pauseRemindersAfterGoal = false
        store.healthEnabled = true
        store.theme = .coral

        // Recreate store from same defaults to verify persistence
        let reloaded = WatterySettings(defaults: defaults)
        XCTAssertEqual(reloaded.unit, .flOz)
        XCTAssertEqual(reloaded.dayStartHour, 4)
        XCTAssertTrue(reloaded.onboardingCompleted)
        XCTAssertTrue(reloaded.remindersEnabled)
        XCTAssertEqual(reloaded.reminderWindowStartMinutes, 8 * 60)
        XCTAssertEqual(reloaded.reminderWindowEndMinutes, 22 * 60)
        XCTAssertEqual(reloaded.reminderIntervalMinutes, 60)
        XCTAssertFalse(reloaded.pauseRemindersAfterGoal)
        XCTAssertTrue(reloaded.healthEnabled)
        XCTAssertEqual(reloaded.theme, .coral)

        reloaded.theme = .teal
        let reloadedAgain = WatterySettings(defaults: defaults)
        XCTAssertEqual(reloadedAgain.theme, .teal)
    }

    func testAppGroupContainerResolvesOnSimulator() {
        let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroup.id
        )
        XCTAssertNotNil(containerURL, "Expected App Group container URL for \(AppGroup.id)")
        if let containerURL {
            XCTAssertTrue(Persistence.storeURL().path.hasPrefix(containerURL.path))
        }
        XCTAssertNotNil(UserDefaults(suiteName: AppGroup.id))
    }
}
