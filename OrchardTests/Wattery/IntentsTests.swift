import SwiftData
import XCTest
@testable import Orchard

@MainActor
private final class SpyIntentReminderScheduler: ReminderScheduling {
    var rescheduleCount = 0

    func reschedule() {
        rescheduleCount += 1
    }
}

@MainActor
final class IntentsTests: XCTestCase {
    private func makeStack() throws -> (
        container: ModelContainer,
        settings: WatterySettings,
        suiteName: String,
        schedulerSpy: SpyIntentReminderScheduler,
        service: HydrationService
    ) {
        let container = try Persistence.inMemory()
        let suiteName = "com.wattery.tests.intents.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = WatterySettings(defaults: defaults)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let spy = SpyIntentReminderScheduler()
        let service = HydrationService(
            context: container.mainContext,
            settings: settings,
            reminderScheduler: spy,
            calendar: cal
        )
        return (container, settings, suiteName, spy, service)
    }

    func testVolumeUnitAppEnumAndPresetEntityQuery() throws {
        XCTAssertEqual(VolumeUnitAppEnum.ml.volumeUnit, .ml)
        XCTAssertEqual(VolumeUnitAppEnum.flOz.volumeUnit, .flOz)
        XCTAssertEqual(VolumeUnitAppEnum(.ml), .ml)
        XCTAssertEqual(VolumeUnitAppEnum(.flOz), .flOz)

        let (container, settings, suiteName, _, _) = try makeStack()
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        settings.unit = .flOz
        let entities = PresetEntityQuery.fetchEntities(
            in: container.mainContext,
            unit: settings.unit,
            seedIfNeeded: true,
            defaults: defaults
        )

        XCTAssertEqual(entities.count, 2)
        XCTAssertEqual(entities.map(\.name), ["Glass", "Bottle"])
        XCTAssertEqual(entities[0].amountML, 250)
        XCTAssertEqual(entities[0].formattedAmount, "8.5 fl oz")
        XCTAssertEqual(entities[1].amountML, 500)
        XCTAssertEqual(entities[1].formattedAmount, "17 fl oz")
    }

    func testLogWaterIntentPresetAndCustomAmount() throws {
        let (container, settings, suiteName, spy, service) = try makeStack()
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try Persistence.seedDefaultsIfNeeded(in: container.mainContext, defaults: defaults)
        let entities = PresetEntityQuery.fetchEntities(in: container.mainContext, unit: .ml)
        let glassEntity = try XCTUnwrap(entities.first(where: { $0.name == "Glass" }))

        let fixedNow = Date(timeIntervalSince1970: 1_781_082_000)
        let presetDialog = try LogWaterIntent.execute(
            preset: glassEntity,
            amount: nil,
            unit: nil,
            service: service,
            settings: settings,
            now: fixedNow
        )

        XCTAssertEqual(presetDialog, "Logged 250 ml. Today's total is 250 ml (13% of your goal).")
        XCTAssertEqual(spy.rescheduleCount, 1)

        // Log 10 fl oz explicitly while settings.unit is ml (~296 ml)
        let flOzDialog = try LogWaterIntent.execute(
            preset: nil,
            amount: 10,
            unit: .flOz,
            service: service,
            settings: settings,
            now: fixedNow
        )
        XCTAssertEqual(flOzDialog, "Logged 296 ml. Today's total is 546 ml (27% of your goal).")
        XCTAssertEqual(spy.rescheduleCount, 2)

        let entries = try container.mainContext.fetch(FetchDescriptor<DrinkEntry>(sortBy: [SortDescriptor(\.amountML)]))
        XCTAssertEqual(entries.count, 2)
        XCTAssertTrue(entries.allSatisfy { $0.source == .shortcut })
        XCTAssertEqual(entries.first?.presetName, "Glass")
        XCTAssertNil(entries.last?.presetName)

        // Invalid amounts throw WatteryIntentError
        XCTAssertThrowsError(
            try LogWaterIntent.execute(
                preset: nil,
                amount: 0,
                unit: .ml,
                service: service,
                settings: settings,
                now: fixedNow
            )
        )
        XCTAssertThrowsError(
            try LogWaterIntent.execute(
                preset: nil,
                amount: 5001,
                unit: .ml,
                service: service,
                settings: settings,
                now: fixedNow
            )
        )
    }

    func testGetTodaysProgressSetDailyTargetAndUndoIntents() throws {
        let (container, settings, suiteName, spy, service) = try makeStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        let fixedNow = Date(timeIntervalSince1970: 1_781_082_000)

        let targetDialog = try SetDailyTargetIntent.execute(
            amount: 1500,
            unit: .ml,
            service: service,
            settings: settings,
            now: fixedNow
        )
        XCTAssertEqual(targetDialog, "Daily target set to 1500 ml.")
        XCTAssertEqual(spy.rescheduleCount, 1)

        _ = try LogWaterIntent.execute(
            preset: nil,
            amount: 1000,
            unit: .ml,
            service: service,
            settings: settings,
            now: fixedNow
        )

        let midProgress = try GetTodaysProgressIntent.snapshot(
            service: service,
            settings: settings,
            now: fixedNow
        )
        XCTAssertEqual(midProgress.consumedML, 1000)
        XCTAssertEqual(midProgress.targetML, 1500)
        XCTAssertEqual(midProgress.remainingML, 500)
        XCTAssertEqual(midProgress.percentage, 67)
        XCTAssertEqual(midProgress.dialog, "You've had 1000 ml of your 1500 ml goal (67%). 500 ml remaining.")

        _ = try LogWaterIntent.execute(
            preset: nil,
            amount: 600,
            unit: .ml,
            service: service,
            settings: settings,
            now: fixedNow
        )

        let completedProgress = try GetTodaysProgressIntent.snapshot(
            service: service,
            settings: settings,
            now: fixedNow
        )
        XCTAssertEqual(completedProgress.consumedML, 1600)
        XCTAssertEqual(completedProgress.remainingML, 0)
        XCTAssertEqual(completedProgress.percentage, 107)
        XCTAssertEqual(completedProgress.dialog, "You've had 1600 ml of your 1500 ml goal (107%). Daily goal reached!")

        let undoDialog = try UndoLastDrinkIntent.execute(service: service, settings: settings)
        XCTAssertEqual(undoDialog, "Removed 600 ml.")

        let secondUndoDialog = try UndoLastDrinkIntent.execute(service: service, settings: settings)
        XCTAssertEqual(secondUndoDialog, "No recent drink to undo.")

        XCTAssertThrowsError(
            try SetDailyTargetIntent.execute(
                amount: 12000,
                unit: .ml,
                service: service,
                settings: settings,
                now: fixedNow
            )
        )
        _ = container
    }
}
