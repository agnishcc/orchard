import Foundation
import SwiftData
@preconcurrency import UserNotifications

@MainActor
enum WatteryNotificationHandler {
    static func handleAction(
        actionIdentifier: String,
        presetAmounts: [String: Int],
        hydrationService: HydrationService? = nil,
        scheduler: ReminderScheduler? = nil,
        router: AppRouter? = nil
    ) async {
        let service = hydrationService ?? HydrationService.shared
        let reminderScheduler = scheduler ?? ReminderScheduler.shared
        let appRouter = router ?? AppRouter.shared

        if actionIdentifier == UNNotificationDefaultActionIdentifier {
            appRouter.open(.wattery, tab: .watteryToday)
            return
        }

        if actionIdentifier == ReminderScheduler.actionSnooze15 {
            await reminderScheduler.scheduleSnooze(minutes: 15)
            return
        }

        if actionIdentifier.hasPrefix(ReminderScheduler.actionPresetPrefix) {
            let uuidString = String(actionIdentifier.dropFirst(ReminderScheduler.actionPresetPrefix.count))
            guard let presetID = UUID(uuidString: uuidString) else { return }

            var descriptor = FetchDescriptor<Preset>(
                predicate: #Predicate { $0.id == presetID }
            )
            descriptor.fetchLimit = 1

            if let preset = try? service.context.fetch(descriptor).first, preset.amountML > 0 {
                _ = try? service.add(amountML: preset.amountML, at: .now, preset: preset, source: .notification)
            } else if let fallbackAmountML = presetAmounts[uuidString], fallbackAmountML > 0 {
                _ = try? service.add(amountML: fallbackAmountML, at: .now, preset: nil, source: .notification)
            }
        }
    }
}
