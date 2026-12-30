import Foundation
import Observation
import SwiftData
@preconcurrency import UserNotifications

@MainActor
protocol NotificationCenterClient: AnyObject {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>)
    func pendingNotificationRequestIdentifiers() async -> [String]
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func add(_ request: UNNotificationRequest) async throws
}

@MainActor
final class UNUserNotificationCenterClient: NotificationCenterClient {
    init() {}

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: options)
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        UNUserNotificationCenter.current().setNotificationCategories(categories)
    }

    func pendingNotificationRequestIdentifiers() async -> [String] {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return requests.map(\.identifier)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await UNUserNotificationCenter.current().add(request)
    }
}

@MainActor
@Observable
final class ReminderScheduler: ReminderScheduling {
    static let shared = ReminderScheduler()

    nonisolated static let categoryIdentifier = "WATER_REMINDER"
    nonisolated static let reminderIdentifierPrefix = "wattery.reminder."
    nonisolated static let snoozeIdentifierPrefix = "wattery.snooze."
    nonisolated static let testIdentifierPrefix = "wattery.test."
    nonisolated static let actionPresetPrefix = "wattery.action.preset."
    nonisolated static let actionSnooze15 = "wattery.action.snooze15"
    nonisolated static let userInfoPresetAmountsKey = "presetAmounts"

    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    @ObservationIgnored
    private let context: ModelContext

    @ObservationIgnored
    private let settings: WatterySettings

    @ObservationIgnored
    private let client: any NotificationCenterClient

    @ObservationIgnored
    private let calendar: Calendar

    @ObservationIgnored
    private let nowProvider: () -> Date

    @ObservationIgnored
    private var rescheduleTask: Task<Void, Never>?

    init(
        context: ModelContext = Persistence.shared.container.mainContext,
        settings: WatterySettings = .shared,
        client: any NotificationCenterClient = UNUserNotificationCenterClient(),
        calendar: Calendar = .current,
        nowProvider: @escaping () -> Date = { .now }
    ) {
        self.context = context
        self.settings = settings
        self.client = client
        self.calendar = calendar
        self.nowProvider = nowProvider
    }

    var isAuthorized: Bool {
        Self.isAuthorizedStatus(authorizationStatus)
    }

    static func isAuthorizedStatus(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral:
            true
        case .notDetermined, .denied:
            false
        @unknown default:
            false
        }
    }

    @discardableResult
    func refreshAuthorizationStatus() async -> UNAuthorizationStatus {
        let status = await client.authorizationStatus()
        authorizationStatus = status
        return status
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await client.requestAuthorization(options: [.alert, .sound, .badge])
            let status = await refreshAuthorizationStatus()
            return granted && Self.isAuthorizedStatus(status)
        } catch {
            _ = await refreshAuthorizationStatus()
            return false
        }
    }

    @discardableResult
    func updateNotificationCategories() -> [String: Int] {
        let allPresets = (try? context.fetch(FetchDescriptor<Preset>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let todayPresets = allPresets.filter(\.showOnToday)
        let quickLogPresets = Array((todayPresets.isEmpty ? allPresets : todayPresets).prefix(2))

        var presetAmounts: [String: Int] = [:]
        var actions: [UNNotificationAction] = quickLogPresets.map { preset in
            presetAmounts[preset.id.uuidString] = preset.amountML
            let formattedAmount = settings.unit.format(milliliters: preset.amountML)
            return UNNotificationAction(
                identifier: "\(Self.actionPresetPrefix)\(preset.id.uuidString)",
                title: String(localized: "Log \(preset.name) (\(formattedAmount))"),
                options: []
            )
        }

        actions.append(
            UNNotificationAction(
                identifier: Self.actionSnooze15,
                title: String(localized: "Snooze 15 min"),
                options: []
            )
        )

        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: actions,
            intentIdentifiers: [],
            options: []
        )
        client.setNotificationCategories([category])
        return presetAmounts
    }

    func configureOnLaunch() async {
        _ = updateNotificationCategories()
        _ = await refreshAuthorizationStatus()
        if settings.remindersEnabled {
            await rescheduleNow()
        }
    }

    func reschedule() {
        rescheduleTask?.cancel()
        rescheduleTask = Task { [weak self] in
            await self?.rescheduleNow()
        }
    }

    func rescheduleNow() async {
        let status = await refreshAuthorizationStatus()
        guard !Task.isCancelled else { return }

        let presetAmounts = updateNotificationCategories()
        let pendingIDs = await client.pendingNotificationRequestIdentifiers()
        guard !Task.isCancelled else { return }

        let reminderIDs = pendingIDs.filter { $0.hasPrefix(Self.reminderIdentifierPrefix) }

        guard settings.remindersEnabled, Self.isAuthorizedStatus(status) else {
            let toRemove = pendingIDs.filter {
                $0.hasPrefix(Self.reminderIdentifierPrefix) || $0.hasPrefix(Self.snoozeIdentifierPrefix)
            }
            if !toRemove.isEmpty {
                client.removePendingNotificationRequests(withIdentifiers: toRemove)
            }
            return
        }

        let now = nowProvider()
        let dayCal = DayCalendar(dayStartHour: settings.dayStartHour, calendar: calendar)
        let today = dayCal.today(now: now)
        let todayInterval = dayCal.interval(for: today)

        let todayTotalML = fetchTodayTotalML(interval: todayInterval)
        let lastDrinkTimestamp = fetchLastDrinkTimestamp(upTo: now)
        let todayTargetML = (try? TargetResolver.target(for: today, in: context)) ?? TargetResolver.defaultTargetML
        let tomorrow = dayCal.addingDays(1, to: today)
        let futureTargetML = (try? TargetResolver.target(for: tomorrow, in: context)) ?? todayTargetML

        let planned = ReminderPlanner.plan(
            ReminderPlanInput(
                now: now,
                lastDrinkTimestamp: lastDrinkTimestamp,
                todayTotalML: todayTotalML,
                todayTargetML: todayTargetML,
                futureDayTargetML: futureTargetML,
                unit: settings.unit,
                windowStartMinutes: settings.reminderWindowStartMinutes,
                windowEndMinutes: settings.reminderWindowEndMinutes,
                intervalMinutes: settings.reminderIntervalMinutes,
                pauseAfterGoal: settings.pauseRemindersAfterGoal,
                dayCalendar: dayCal
            )
        )

        if !reminderIDs.isEmpty {
            client.removePendingNotificationRequests(withIdentifiers: reminderIDs)
        }

        for (index, item) in planned.enumerated() {
            guard !Task.isCancelled else { return }

            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.categoryIdentifier = Self.categoryIdentifier
            content.userInfo = [Self.userInfoPresetAmountsKey: presetAmounts]

            let delay = max(1, item.fireDate.timeIntervalSince(now))
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            let request = UNNotificationRequest(
                identifier: "\(Self.reminderIdentifierPrefix)\(index)",
                content: content,
                trigger: trigger
            )
            try? await client.add(request)
        }
    }

    func scheduleSnooze(minutes: Int = 15) async {
        let status = await refreshAuthorizationStatus()
        guard Self.isAuthorizedStatus(status) else { return }

        let presetAmounts = updateNotificationCategories()
        let pendingIDs = await client.pendingNotificationRequestIdentifiers()
        let existingSnoozes = pendingIDs.filter { $0.hasPrefix(Self.snoozeIdentifierPrefix) }
        if !existingSnoozes.isEmpty {
            client.removePendingNotificationRequests(withIdentifiers: existingSnoozes)
        }

        let now = nowProvider()
        let dayCal = DayCalendar(dayStartHour: settings.dayStartHour, calendar: calendar)
        let today = dayCal.today(now: now)
        let todayTotalML = fetchTodayTotalML(interval: dayCal.interval(for: today))
        let todayTargetML = (try? TargetResolver.target(for: today, in: context)) ?? TargetResolver.defaultTargetML
        let remaining = max(0, todayTargetML - todayTotalML)

        let content = UNMutableNotificationContent()
        content.title = ReminderPlanner.defaultTitle
        if remaining > 0 {
            let formatted = settings.unit.format(milliliters: remaining)
            content.body = String(localized: "\(formatted) to go")
        } else {
            content.body = String(localized: "Time to hydrate")
        }
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = [Self.userInfoPresetAmountsKey: presetAmounts]

        let delay = TimeInterval(max(1, minutes) * 60)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        let request = UNNotificationRequest(
            identifier: "\(Self.snoozeIdentifierPrefix)\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        try? await client.add(request)
    }

    #if DEBUG
    @discardableResult
    func scheduleTestReminder(seconds: TimeInterval = 10) async -> Bool {
        var status = await refreshAuthorizationStatus()
        if status == .notDetermined {
            let granted = await requestAuthorization()
            guard granted else { return false }
            status = authorizationStatus
        }
        guard Self.isAuthorizedStatus(status) else { return false }

        let presetAmounts = updateNotificationCategories()

        let content = UNMutableNotificationContent()
        content.title = ReminderPlanner.defaultTitle
        content.body = "Test reminder — long press for quick-log"
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = [Self.userInfoPresetAmountsKey: presetAmounts]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let request = UNNotificationRequest(
            identifier: "\(Self.testIdentifierPrefix)\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        do {
            try await client.add(request)
            return true
        } catch {
            return false
        }
    }
    #endif

    private func fetchTodayTotalML(interval: DateInterval) -> Int {
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end }
        )
        let entries = (try? context.fetch(descriptor)) ?? []
        return entries.reduce(0) { $0 + $1.amountML }
    }

    private func fetchLastDrinkTimestamp(upTo now: Date) -> Date? {
        var descriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp <= now },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first?.timestamp
    }
}
