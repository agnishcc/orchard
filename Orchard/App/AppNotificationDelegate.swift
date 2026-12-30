import Foundation
@preconcurrency import UserNotifications

/// iOS allows one notification delegate per app, so this routes each response
/// to the mini app that owns its category.
final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = AppNotificationDelegate()

    private override init() {
        super.init()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
        let actionIdentifier = response.actionIdentifier

        switch content.categoryIdentifier {
        case ReminderScheduler.categoryIdentifier:
            let presetAmounts = (content.userInfo[ReminderScheduler.userInfoPresetAmountsKey] as? [String: Int]) ?? [:]
            await WatteryNotificationHandler.handleAction(
                actionIdentifier: actionIdentifier,
                presetAmounts: presetAmounts
            )
        default:
            break
        }
    }
}
