import SwiftData
@preconcurrency import UserNotifications
import XCTest
@testable import Orchard

@MainActor
private final class MockNotificationCenterClient: NotificationCenterClient {
    var status: UNAuthorizationStatus = .authorized
    var requestAuthorizationResult = true
    var requestAuthorizationCalls = 0
    var categoriesHistory: [Set<UNNotificationCategory>] = []
    var pendingRequests: [UNNotificationRequest] = []
    var preExistingIdentifiers: [String] = []
    var removedIdentifiers: [String] = []

    func authorizationStatus() async -> UNAuthorizationStatus {
        status
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestAuthorizationCalls += 1
        if requestAuthorizationResult {
            status = .authorized
        } else {
            status = .denied
        }
        return requestAuthorizationResult
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        categoriesHistory.append(categories)
    }

    func pendingNotificationRequestIdentifiers() async -> [String] {
        preExistingIdentifiers + pendingRequests.map(\.identifier)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        removedIdentifiers.append(contentsOf: identifiers)
        let idSet = Set(identifiers)
        preExistingIdentifiers.removeAll { idSet.contains($0) }
        pendingRequests.removeAll { idSet.contains($0.identifier) }
    }

    func add(_ request: UNNotificationRequest) async throws {
        pendingRequests.append(request)
    }
}

@MainActor
final class ReminderSchedulerTests: XCTestCase {
    private func makeTestStack(
        now: Date = Date(timeIntervalSince1970: 1_781_082_000) // fixed UTC date
    ) throws -> (
        container: ModelContainer,
        settings: WatterySettings,
        suiteName: String,
        client: MockNotificationCenterClient,
        scheduler: ReminderScheduler,
        service: HydrationService
    ) {
        let container = try Persistence.inMemory()
        let suiteName = "com.wattery.tests.reminders.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = WatterySettings(defaults: defaults)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let client = MockNotificationCenterClient()
        let scheduler = ReminderScheduler(
            context: container.mainContext,
            settings: settings,
            client: client,
            calendar: cal,
            nowProvider: { now }
        )
        let service = HydrationService(
            context: container.mainContext,
            settings: settings,
            reminderScheduler: scheduler,
            calendar: cal
        )
        return (container, settings, suiteName, client, scheduler, service)
    }

    func testCategoryUsesTopTwoTodayPresetsAndSnoozeWithBackgroundOptions() throws {
        let (container, settings, suiteName, client, scheduler, _) = try makeTestStack()
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let hidden = Preset(name: "Hidden", amountML: 100, sortOrder: 0, showOnToday: false)
        let glass = Preset(name: "Glass", amountML: 250, sortOrder: 1, showOnToday: true)
        let bottle = Preset(name: "Bottle", amountML: 500, sortOrder: 2, showOnToday: true)
        let jug = Preset(name: "Jug", amountML: 1000, sortOrder: 3, showOnToday: true)
        container.mainContext.insert(hidden)
        container.mainContext.insert(glass)
        container.mainContext.insert(bottle)
        container.mainContext.insert(jug)
        try container.mainContext.save()

        settings.unit = .ml
        let amounts = scheduler.updateNotificationCategories()

        XCTAssertEqual(amounts[glass.id.uuidString], 250)
        XCTAssertEqual(amounts[bottle.id.uuidString], 500)
        XCTAssertNil(amounts[jug.id.uuidString])
        XCTAssertNil(amounts[hidden.id.uuidString])

        let category = try XCTUnwrap(client.categoriesHistory.last?.first)
        XCTAssertEqual(category.identifier, ReminderScheduler.categoryIdentifier)
        XCTAssertEqual(category.actions.count, 3)
        XCTAssertEqual(category.actions[0].identifier, "\(ReminderScheduler.actionPresetPrefix)\(glass.id.uuidString)")
        XCTAssertEqual(category.actions[0].title, "Log Glass (250 ml)")
        XCTAssertEqual(category.actions[0].options, [])
        XCTAssertEqual(category.actions[1].identifier, "\(ReminderScheduler.actionPresetPrefix)\(bottle.id.uuidString)")
        XCTAssertEqual(category.actions[1].title, "Log Bottle (500 ml)")
        XCTAssertEqual(category.actions[1].options, [])
        XCTAssertEqual(category.actions[2].identifier, ReminderScheduler.actionSnooze15)
        XCTAssertEqual(category.actions[2].title, "Snooze 15 min")
        XCTAssertEqual(category.actions[2].options, [])
    }

    func testRescheduleReplacesOnlyWatteryRequestsAndClearsWhenDisabled() async throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = cal.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 8, minute: 0))!
        let (container, settings, suiteName, client, scheduler, _) = try makeTestStack(now: now)
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let glass = Preset(name: "Glass", amountML: 250, sortOrder: 0, showOnToday: true)
        container.mainContext.insert(glass)
        try container.mainContext.save()

        client.preExistingIdentifiers = ["wattery.reminder.old", "unrelated.external.reminder"]
        settings.remindersEnabled = true
        settings.reminderWindowStartMinutes = 9 * 60
        settings.reminderWindowEndMinutes = 12 * 60
        settings.reminderIntervalMinutes = 90

        await scheduler.rescheduleNow()

        XCTAssertTrue(client.removedIdentifiers.contains("wattery.reminder.old"))
        XCTAssertFalse(client.removedIdentifiers.contains("unrelated.external.reminder"))
        XCTAssertTrue(client.preExistingIdentifiers.contains("unrelated.external.reminder"))
        XCTAssertFalse(client.pendingRequests.isEmpty)
        XCTAssertTrue(client.pendingRequests.allSatisfy { $0.identifier.hasPrefix(ReminderScheduler.reminderIdentifierPrefix) })
        XCTAssertEqual(client.pendingRequests.first?.content.categoryIdentifier, ReminderScheduler.categoryIdentifier)

        let storedAmounts = client.pendingRequests.first?.content.userInfo[ReminderScheduler.userInfoPresetAmountsKey] as? [String: Int]
        XCTAssertEqual(storedAmounts?[glass.id.uuidString], 250)

        // Disabling reminders removes Wattery requests while preserving non-Wattery requests
        settings.remindersEnabled = false
        await scheduler.rescheduleNow()
        XCTAssertTrue(client.pendingRequests.isEmpty)
        XCTAssertEqual(client.preExistingIdentifiers, ["unrelated.external.reminder"])
    }

    func testConfigureOnLaunchNeverRequestsAuthorization() async throws {
        let (container, settings, suiteName, client, scheduler, _) = try makeTestStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        client.status = .notDetermined
        settings.remindersEnabled = true
        await scheduler.configureOnLaunch()

        XCTAssertEqual(client.requestAuthorizationCalls, 0)
        XCTAssertFalse(client.categoriesHistory.isEmpty)
    }

    func testNotificationDelegateQuickLogSnoozeAndDefaultTap() async throws {
        let (container, settings, suiteName, client, scheduler, service) = try makeTestStack()
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let glass = Preset(name: "Glass", amountML: 250, sortOrder: 0, showOnToday: true)
        container.mainContext.insert(glass)
        try container.mainContext.save()

        let delegate = WatteryNotificationHandler.self
        let router = AppRouter(defaults: UserDefaults(suiteName: suiteName)!)
        router.open(.botq)

        // 1. Quick-log existing preset
        await delegate.handleAction(
            actionIdentifier: "\(ReminderScheduler.actionPresetPrefix)\(glass.id.uuidString)",
            presetAmounts: [glass.id.uuidString: 250],
            hydrationService: service,
            scheduler: scheduler,
            router: router
        )

        var entries = try container.mainContext.fetch(FetchDescriptor<DrinkEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.amountML, 250)
        XCTAssertEqual(entries.first?.presetName, "Glass")
        XCTAssertEqual(entries.first?.source, .notification)
        XCTAssertEqual(router.selectedApp, .botq) // did not switch app

        // 2. Quick-log deleted preset falls back to userInfo amount
        let deletedID = UUID()
        await delegate.handleAction(
            actionIdentifier: "\(ReminderScheduler.actionPresetPrefix)\(deletedID.uuidString)",
            presetAmounts: [deletedID.uuidString: 350],
            hydrationService: service,
            scheduler: scheduler,
            router: router
        )
        entries = try container.mainContext.fetch(FetchDescriptor<DrinkEntry>(sortBy: [SortDescriptor(\.amountML)]))
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.last?.amountML, 350)
        XCTAssertNil(entries.last?.presetName)
        XCTAssertEqual(entries.last?.source, .notification)

        // 3. Snooze action schedules a snooze request
        settings.remindersEnabled = true
        await delegate.handleAction(
            actionIdentifier: ReminderScheduler.actionSnooze15,
            presetAmounts: [:],
            hydrationService: service,
            scheduler: scheduler,
            router: router
        )
        XCTAssertTrue(client.pendingRequests.contains { $0.identifier.hasPrefix(ReminderScheduler.snoozeIdentifierPrefix) })

        // 4. Default tap opens Wattery on Today
        await delegate.handleAction(
            actionIdentifier: UNNotificationDefaultActionIdentifier,
            presetAmounts: [:],
            hydrationService: service,
            scheduler: scheduler,
            router: router
        )
        XCTAssertEqual(router.selectedApp, .wattery)
        XCTAssertEqual(router.selectedTab, .watteryToday)
    }
}
