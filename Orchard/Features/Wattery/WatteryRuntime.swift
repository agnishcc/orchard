import SwiftData
import SwiftUI
import UIKit

/// Connects Wattery's shared services to the Orchard shell.
@MainActor
enum WatteryRuntime {
    /// Runs at process launch, including background launches from Shortcuts.
    static func bootstrap() {
        try? Persistence.seedDefaultsIfNeeded(in: Persistence.shared.container.mainContext)
        HydrationService.shared.healthSync = HealthSync.shared
        HydrationService.shared.reminderScheduler = ReminderScheduler.shared
    }
}

private struct WatteryLifecycleModifier: ViewModifier {
    @Environment(WatterySettings.self) private var settings
    @Environment(ReminderScheduler.self) private var reminderScheduler
    @Environment(HealthSync.self) private var healthSync
    @Environment(\.scenePhase) private var scenePhase

    /// Every setting that changes when reminders should fire.
    private struct ReminderInputs: Equatable {
        let unit: VolumeUnit
        let dayStartHour: Int
        let enabled: Bool
        let windowStart: Int
        let windowEnd: Int
        let interval: Int
        let pauseAfterGoal: Bool
    }

    private var reminderInputs: ReminderInputs {
        ReminderInputs(
            unit: settings.unit,
            dayStartHour: settings.dayStartHour,
            enabled: settings.remindersEnabled,
            windowStart: settings.reminderWindowStartMinutes,
            windowEnd: settings.reminderWindowEndMinutes,
            interval: settings.reminderIntervalMinutes,
            pauseAfterGoal: settings.pauseRemindersAfterGoal
        )
    }

    func body(content: Content) -> some View {
        content
            .task {
                await reminderScheduler.configureOnLaunch()
                if settings.healthEnabled {
                    await healthSync.retryPendingSyncs()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else { return }
                reminderScheduler.reschedule()
                if settings.healthEnabled {
                    Task {
                        await healthSync.retryPendingSyncs()
                    }
                }
            }
            .onChange(of: reminderInputs) { _, _ in
                reminderScheduler.reschedule()
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                reminderScheduler.reschedule()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                reminderScheduler.reschedule()
            }
    }
}

private struct WatteryAccentModifier: ViewModifier {
    @Environment(WatterySettings.self) private var settings

    func body(content: Content) -> some View {
        content.appAccent(settings.theme)
    }
}

extension View {
    func watteryEnvironment() -> some View {
        environment(WatterySettings.shared)
            .environment(HydrationService.shared)
            .environment(ReminderScheduler.shared)
            .environment(HealthSync.shared)
            .modelContainer(Persistence.shared.container)
    }

    func watteryLifecycle() -> some View {
        modifier(WatteryLifecycleModifier())
    }

    /// Wattery's settings can be opened while another app is selected, so its
    /// pages set their own accent. Pushed pages don't inherit it from each other.
    func watteryAccent() -> some View {
        modifier(WatteryAccentModifier())
    }
}
