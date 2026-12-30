import SwiftData
import XCTest
@testable import Orchard

@MainActor
final class TodayViewModelTests: XCTestCase {
    private func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    private func makeFixture(dayStartHour: Int = 0, now: Date) throws -> (
        ModelContainer,
        WatterySettings,
        HydrationService,
        TodayViewModel,
        String
    ) {
        let container = try Persistence.inMemory()
        let suiteName = "com.wattery.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = WatterySettings(defaults: defaults)
        settings.dayStartHour = dayStartHour

        let cal = utcCalendar()
        let service = HydrationService(context: container.mainContext, settings: settings, calendar: cal)
        let viewModel = TodayViewModel(
            hydrationService: service,
            settings: settings,
            calendar: cal,
            undoDismissDuration: .milliseconds(60),
            now: now
        )
        return (container, settings, service, viewModel, suiteName)
    }

    func testTodayFilteringRespectsDayStartHourAndTotals() throws {
        let cal = utcCalendar()
        // 2026-12-14 02:00 UTC -> logical day Dec 13 when dayStartHour == 4
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 2, minute: 0))!
        let (container, _, service, viewModel, suiteName) = try makeFixture(dayStartHour: 4, now: now)
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        try service.setDailyTarget(1000, now: now)

        let beforeBoundary = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 3, minute: 59))!
        let dec13Start = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 4, minute: 0))!
        let dec13Evening = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 20, minute: 0))!
        let dec14Early = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 1, minute: 30))!

        try service.add(amountML: 300, at: beforeBoundary) // Dec 12
        let e1 = try service.add(amountML: 250, at: dec13Start)
        let e2 = try service.add(amountML: 500, at: dec13Evening)
        let e3 = try service.add(amountML: 450, at: dec14Early)

        viewModel.refresh(now: now)

        XCTAssertEqual(viewModel.currentDay, HydrationDay(year: 2026, month: 12, day: 13))
        XCTAssertEqual(viewModel.entries.map(\.id), [e3.id, e2.id, e1.id])
        XCTAssertEqual(viewModel.totalML, 1200)
        XCTAssertEqual(viewModel.targetML, 1000)
        XCTAssertEqual(viewModel.remainingML, 0)
        XCTAssertEqual(viewModel.surplusML, 200)
        XCTAssertEqual(viewModel.percentage, 1.2, accuracy: 0.0001)
        XCTAssertEqual(viewModel.percentageInteger, 120)
    }

    func testGoalCrossingDetectionAndUndoBannerBehavior() async throws {
        let cal = utcCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 10, minute: 0))!
        let (container, _, service, viewModel, suiteName) = try makeFixture(now: now)
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        try service.setDailyTarget(500, now: now)
        viewModel.refresh(now: now)

        let firstOutcome = try viewModel.log(amountML: 250, now: now)
        XCTAssertFalse(firstOutcome.reachedGoalFirstTime)
        XCTAssertTrue(viewModel.showUndoBanner)
        XCTAssertEqual(viewModel.undoMessage, "+250 ml")

        let secondOutcome = try viewModel.log(amountML: 250, now: now.addingTimeInterval(60))
        XCTAssertTrue(secondOutcome.reachedGoalFirstTime)
        XCTAssertEqual(viewModel.totalML, 500)

        let thirdOutcome = try viewModel.log(amountML: 250, now: now.addingTimeInterval(120))
        XCTAssertFalse(thirdOutcome.reachedGoalFirstTime)
        XCTAssertEqual(viewModel.totalML, 750)

        let undone = try viewModel.undoLast(now: now.addingTimeInterval(125))
        XCTAssertEqual(undone?.id, thirdOutcome.entryID)
        XCTAssertFalse(viewModel.showUndoBanner)
        XCTAssertNil(viewModel.undoMessage)
        XCTAssertEqual(viewModel.totalML, 500)

        // Log again and allow the short auto-dismiss timer to expire
        _ = try viewModel.log(amountML: 100, now: now.addingTimeInterval(130))
        XCTAssertTrue(viewModel.showUndoBanner)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(viewModel.showUndoBanner)
    }

    func testDayRolloverRefreshUpdatesDayAndBoundary() throws {
        let cal = utcCalendar()
        let beforeRollover = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 3, minute: 50))!
        let afterRollover = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 4, minute: 1))!
        let (container, _, service, viewModel, suiteName) = try makeFixture(dayStartHour: 4, now: beforeRollover)
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        _ = try viewModel.log(amountML: 250, now: beforeRollover)
        XCTAssertEqual(viewModel.currentDay, HydrationDay(year: 2026, month: 12, day: 13))
        XCTAssertEqual(viewModel.totalML, 250)

        viewModel.refresh(now: afterRollover)
        XCTAssertEqual(viewModel.currentDay, HydrationDay(year: 2026, month: 12, day: 14))
        XCTAssertEqual(viewModel.totalML, 0)
        XCTAssertTrue(viewModel.entries.isEmpty)
        XCTAssertNotNil(service)
    }

    func testHydrationValidationAndWeightSuggestion() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(HydrationValidation.validateDrinkAmount("250", unit: .ml, locale: us), .valid(250))
        XCTAssertEqual(HydrationValidation.validateDrinkAmount("5000", unit: .ml, locale: us), .valid(5000))
        XCTAssertEqual(
            HydrationValidation.validateDrinkAmount("5001", unit: .ml, locale: us),
            .exceedsMaximum(maxML: 5000)
        )
        XCTAssertEqual(HydrationValidation.validateDrinkAmount("0", unit: .ml, locale: us), .invalidNumber)
        XCTAssertEqual(HydrationValidation.validateDrinkAmount("", unit: .ml, locale: us), .empty)

        // 169 fl oz = 4998 ml (valid), 170 fl oz = 5027 ml (exceeds 5000 ml)
        XCTAssertEqual(HydrationValidation.validateDrinkAmount("169", unit: .flOz, locale: us), .valid(4998))
        XCTAssertEqual(
            HydrationValidation.validateDrinkAmount("170", unit: .flOz, locale: us),
            .exceedsMaximum(maxML: 5000)
        )

        XCTAssertEqual(
            HydrationValidation.validateTargetAmount("10001", unit: .ml, locale: us),
            .exceedsMaximum(maxML: 10_000)
        )
        XCTAssertEqual(HydrationValidation.validateTargetAmount("2500", unit: .ml, locale: us), .valid(2500))

        XCTAssertEqual(HydrationValidation.editableString(forMilliliters: 250, unit: .ml, locale: us), "250")
        XCTAssertEqual(HydrationValidation.editableString(forMilliliters: 250, unit: .flOz, locale: us), "8.5")
        XCTAssertEqual(HydrationValidation.editableString(forMilliliters: 237, unit: .flOz, locale: us), "8")

        // 70 kg * 33 = 2310 -> nearest 50 = 2300 ml
        XCTAssertEqual(HydrationValidation.suggestedTargetML(weightInput: "70", weightUnit: .kg, locale: us), 2300)
        // 154 lb * 0.45359237 * 33 = 2305 -> nearest 50 = 2300 ml
        XCTAssertEqual(HydrationValidation.suggestedTargetML(weightInput: "154", weightUnit: .lb, locale: us), 2300)
        XCTAssertNil(HydrationValidation.suggestedTargetML(weightInput: "0", weightUnit: .kg, locale: us))
    }
}
