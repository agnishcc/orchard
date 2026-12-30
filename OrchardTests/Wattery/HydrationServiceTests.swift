import SwiftData
import XCTest
@testable import Orchard

@MainActor
private final class SpyHealthSync: HealthSyncing {
    var addedEntries: [(id: UUID, amountML: Int)] = []
    var updatedEntries: [(id: UUID, amountML: Int, timestamp: Date)] = []
    var deletedSampleIDs: [UUID?] = []

    func entryAdded(_ entry: DrinkEntry) {
        addedEntries.append((entry.id, entry.amountML))
    }

    func entryUpdated(_ entry: DrinkEntry) {
        updatedEntries.append((entry.id, entry.amountML, entry.timestamp))
    }

    func entryDeleted(healthSampleID: UUID?) {
        deletedSampleIDs.append(healthSampleID)
    }
}

@MainActor
private final class SpyReminderScheduler: ReminderScheduling {
    var rescheduleCount = 0

    func reschedule() {
        rescheduleCount += 1
    }
}

@MainActor
final class HydrationServiceTests: XCTestCase {
    private func makeContextAndSettings() throws -> (ModelContainer, WatterySettings, String) {
        let container = try Persistence.inMemory()
        let suiteName = "com.wattery.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = WatterySettings(defaults: defaults)
        return (container, settings, suiteName)
    }

    func testAddEntryWithPresetSnapshotsNameAndIDAndInvokesHooks() throws {
        let (container, settings, suiteName) = try makeContextAndSettings()
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let context = container.mainContext
        let healthSpy = SpyHealthSync()
        let reminderSpy = SpyReminderScheduler()
        let service = HydrationService(
            context: context,
            settings: settings,
            healthSync: healthSpy,
            reminderScheduler: reminderSpy
        )

        let preset = Preset(name: "Glass", amountML: 250, symbolName: "drop.fill", sortOrder: 0)
        context.insert(preset)
        try context.save()

        let timestamp = Date(timeIntervalSince1970: 1_770_000_000)
        let entry = try service.add(amountML: preset.amountML, at: timestamp, preset: preset, source: .app)

        XCTAssertEqual(entry.amountML, 250)
        XCTAssertEqual(entry.presetName, "Glass")
        XCTAssertEqual(entry.presetID, preset.id)
        XCTAssertEqual(entry.source, .app)
        XCTAssertEqual(entry.timestamp, timestamp)
        XCTAssertEqual(service.lastLoggedEntryID, entry.id)
        XCTAssertEqual(service.changeRevision, 1)
        XCTAssertEqual(healthSpy.addedEntries.count, 1)
        XCTAssertEqual(healthSpy.addedEntries.first?.id, entry.id)
        XCTAssertEqual(reminderSpy.rescheduleCount, 1)

        // Modifying or deleting the preset later must NOT alter the logged DrinkEntry snapshot.
        preset.name = "Big Mug"
        preset.amountML = 400
        try context.save()
        context.delete(preset)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<DrinkEntry>())
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.presetName, "Glass")
        XCTAssertEqual(fetched.first?.amountML, 250)
    }

    func testAddCustomEntryAndValidation() throws {
        let (container, settings, suiteName) = try makeContextAndSettings()
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let service = HydrationService(context: container.mainContext, settings: settings)
        let entry = try service.add(amountML: 325, source: .shortcut)

        XCTAssertNil(entry.presetName)
        XCTAssertNil(entry.presetID)
        XCTAssertEqual(entry.source, .shortcut)

        XCTAssertThrowsError(try service.add(amountML: 0)) { error in
            XCTAssertEqual(error as? HydrationServiceError, .invalidAmount)
        }
        XCTAssertThrowsError(try service.add(amountML: -50)) { error in
            XCTAssertEqual(error as? HydrationServiceError, .invalidAmount)
        }
    }

    func testUpdateEntryMutatesValuesAndInvokesHooks() throws {
        let (container, settings, suiteName) = try makeContextAndSettings()
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let healthSpy = SpyHealthSync()
        let reminderSpy = SpyReminderScheduler()
        let service = HydrationService(
            context: container.mainContext,
            settings: settings,
            healthSync: healthSpy,
            reminderScheduler: reminderSpy
        )

        let entry = try service.add(amountML: 250)
        let newTimestamp = entry.timestamp.addingTimeInterval(-3600)
        try service.update(entry: entry, amountML: 400, timestamp: newTimestamp)

        XCTAssertEqual(entry.amountML, 400)
        XCTAssertEqual(entry.timestamp, newTimestamp)
        XCTAssertEqual(service.changeRevision, 2)
        XCTAssertEqual(healthSpy.updatedEntries.count, 1)
        XCTAssertEqual(healthSpy.updatedEntries.first?.amountML, 400)
        XCTAssertEqual(reminderSpy.rescheduleCount, 2)

        XCTAssertThrowsError(try service.update(entry: entry, amountML: 0, timestamp: newTimestamp)) { error in
            XCTAssertEqual(error as? HydrationServiceError, .invalidAmount)
        }
    }

    func testDeleteEntryClearsUndoReferenceAndInvokesHooks() throws {
        let (container, settings, suiteName) = try makeContextAndSettings()
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let healthSpy = SpyHealthSync()
        let reminderSpy = SpyReminderScheduler()
        let service = HydrationService(
            context: container.mainContext,
            settings: settings,
            healthSync: healthSpy,
            reminderScheduler: reminderSpy
        )

        let sampleID = UUID()
        let entry = try service.add(amountML: 300)
        entry.healthSampleID = sampleID
        try container.mainContext.save()

        try service.delete(entry: entry)

        XCTAssertNil(service.lastLoggedEntryID)
        XCTAssertEqual(service.changeRevision, 2)
        XCTAssertEqual(healthSpy.deletedSampleIDs, [sampleID])
        XCTAssertEqual(reminderSpy.rescheduleCount, 2)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<DrinkEntry>()), 0)
        XCTAssertNil(try service.undoLast())
    }

    func testUndoLastDeletesMostRecentEntryAndClearsUndoReference() throws {
        let (container, settings, suiteName) = try makeContextAndSettings()
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let healthSpy = SpyHealthSync()
        let reminderSpy = SpyReminderScheduler()
        let service = HydrationService(
            context: container.mainContext,
            settings: settings,
            healthSync: healthSpy,
            reminderScheduler: reminderSpy
        )

        let first = try service.add(amountML: 250)
        let second = try service.add(amountML: 500)
        let secondID = second.id
        let sampleID = UUID()
        second.healthSampleID = sampleID
        try container.mainContext.save()

        let undone = try service.undoLast()
        XCTAssertEqual(undone?.id, secondID)
        XCTAssertNil(service.lastLoggedEntryID)
        XCTAssertEqual(service.changeRevision, 3)
        XCTAssertEqual(healthSpy.deletedSampleIDs, [sampleID])
        XCTAssertEqual(reminderSpy.rescheduleCount, 3)

        let remaining = try container.mainContext.fetch(FetchDescriptor<DrinkEntry>())
        XCTAssertEqual(remaining.map(\.id), [first.id])

        // Second undo does nothing
        XCTAssertNil(try service.undoLast())
        XCTAssertEqual(reminderSpy.rescheduleCount, 3)
    }

    func testSetDailyTargetRespectsDayStartHourAndReschedules() throws {
        let (container, settings, suiteName) = try makeContextAndSettings()
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        settings.dayStartHour = 4

        let reminderSpy = SpyReminderScheduler()
        let service = HydrationService(
            context: container.mainContext,
            settings: settings,
            reminderScheduler: reminderSpy,
            calendar: cal
        )

        // 2026-12-14 02:30 UTC belongs to logical day 2026-12-13 when dayStartHour == 4
        let earlyMorning = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 2, minute: 30))!
        try service.setDailyTarget(2600, now: earlyMorning)

        XCTAssertEqual(service.changeRevision, 1)
        XCTAssertEqual(reminderSpy.rescheduleCount, 1)

        let dec13 = HydrationDay(year: 2026, month: 12, day: 13)
        let dec14 = HydrationDay(year: 2026, month: 12, day: 14)
        XCTAssertEqual(try TargetResolver.target(for: dec13, in: container.mainContext), 2600)
        XCTAssertEqual(try TargetResolver.target(for: dec14, in: container.mainContext), 2600)

        XCTAssertThrowsError(try service.setDailyTarget(0)) { error in
            XCTAssertEqual(error as? HydrationServiceError, .invalidTarget)
        }
    }
}
