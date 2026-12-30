import Foundation
import Observation

@MainActor
@Observable
final class WatterySettings {
    static let shared = WatterySettings()

    private enum Key {
        static let unit = "wattery.settings.unit"
        static let dayStartHour = "wattery.settings.dayStartHour"
        static let onboardingCompleted = "wattery.settings.onboardingCompleted"
        static let remindersEnabled = "wattery.settings.remindersEnabled"
        static let reminderWindowStartMinutes = "wattery.settings.reminderWindowStartMinutes"
        static let reminderWindowEndMinutes = "wattery.settings.reminderWindowEndMinutes"
        static let reminderIntervalMinutes = "wattery.settings.reminderIntervalMinutes"
        static let pauseRemindersAfterGoal = "wattery.settings.pauseRemindersAfterGoal"
        static let healthEnabled = "wattery.settings.healthEnabled"
        static let theme = "wattery.settings.theme"
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    var unit: VolumeUnit {
        didSet {
            defaults.set(unit.rawValue, forKey: Key.unit)
        }
    }

    var dayStartHour: Int {
        didSet {
            let clamped = Self.clampDayStartHour(dayStartHour)
            if clamped != dayStartHour {
                dayStartHour = clamped
                return
            }
            defaults.set(clamped, forKey: Key.dayStartHour)
        }
    }

    var onboardingCompleted: Bool {
        didSet {
            defaults.set(onboardingCompleted, forKey: Key.onboardingCompleted)
        }
    }

    var remindersEnabled: Bool {
        didSet {
            defaults.set(remindersEnabled, forKey: Key.remindersEnabled)
        }
    }

    var reminderWindowStartMinutes: Int {
        didSet {
            defaults.set(reminderWindowStartMinutes, forKey: Key.reminderWindowStartMinutes)
        }
    }

    var reminderWindowEndMinutes: Int {
        didSet {
            defaults.set(reminderWindowEndMinutes, forKey: Key.reminderWindowEndMinutes)
        }
    }

    var reminderIntervalMinutes: Int {
        didSet {
            defaults.set(reminderIntervalMinutes, forKey: Key.reminderIntervalMinutes)
        }
    }

    var pauseRemindersAfterGoal: Bool {
        didSet {
            defaults.set(pauseRemindersAfterGoal, forKey: Key.pauseRemindersAfterGoal)
        }
    }

    var healthEnabled: Bool {
        didSet {
            defaults.set(healthEnabled, forKey: Key.healthEnabled)
        }
    }

    var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: Key.theme)
        }
    }

    init(defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
        self.unit = defaults.string(forKey: Key.unit).flatMap(VolumeUnit.init(rawValue:)) ?? .ml
        self.dayStartHour = Self.clampDayStartHour(defaults.object(forKey: Key.dayStartHour) as? Int ?? 0)
        self.onboardingCompleted = defaults.object(forKey: Key.onboardingCompleted) as? Bool ?? false
        self.remindersEnabled = defaults.object(forKey: Key.remindersEnabled) as? Bool ?? false
        self.reminderWindowStartMinutes = defaults.object(forKey: Key.reminderWindowStartMinutes) as? Int ?? 9 * 60
        self.reminderWindowEndMinutes = defaults.object(forKey: Key.reminderWindowEndMinutes) as? Int ?? 21 * 60
        self.reminderIntervalMinutes = defaults.object(forKey: Key.reminderIntervalMinutes) as? Int ?? 90
        self.pauseRemindersAfterGoal = defaults.object(forKey: Key.pauseRemindersAfterGoal) as? Bool ?? true
        self.healthEnabled = defaults.object(forKey: Key.healthEnabled) as? Bool ?? false
        self.theme = defaults.string(forKey: Key.theme).flatMap(AppTheme.init(rawValue:)) ?? .ocean
    }

    private static func clampDayStartHour(_ hour: Int) -> Int {
        min(max(hour, DayCalendar.validStartHourRange.lowerBound), DayCalendar.validStartHourRange.upperBound)
    }
}
