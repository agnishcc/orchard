import SwiftUI
import UIKit

struct RemindersSettingsView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(ReminderScheduler.self) private var reminderScheduler
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var isRequestingPermission = false
    #if DEBUG
    @State private var debugStatusMessage: String?
    #endif

    static let intervalOptions: [(minutes: Int, label: String)] = [
        (30, String(localized: "30 min")),
        (45, String(localized: "45 min")),
        (60, String(localized: "1 hour")),
        (90, String(localized: "90 min")),
        (120, String(localized: "2 hours")),
        (180, String(localized: "3 hours")),
        (240, String(localized: "4 hours")),
    ]

    private var remindersToggleBinding: Binding<Bool> {
        Binding(
            get: {
                settings.remindersEnabled && reminderScheduler.authorizationStatus != .denied
            },
            set: { newValue in
                handleToggleChange(newValue)
            }
        )
    }

    private var windowStartBinding: Binding<Date> {
        Binding(
            get: { dateFromMinutes(settings.reminderWindowStartMinutes) },
            set: { settings.reminderWindowStartMinutes = minutesFromDate($0) }
        )
    }

    private var windowEndBinding: Binding<Date> {
        Binding(
            get: { dateFromMinutes(settings.reminderWindowEndMinutes) },
            set: { settings.reminderWindowEndMinutes = minutesFromDate($0) }
        )
    }

    private var isWindowValid: Bool {
        settings.reminderWindowEndMinutes > settings.reminderWindowStartMinutes
    }

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Toggle("Smart Reminders", isOn: remindersToggleBinding)
                    .disabled(isRequestingPermission)
            } footer: {
                Text("Resets the reminder timer whenever you log a drink.")
            }

            if reminderScheduler.authorizationStatus == .denied {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Notifications Disabled", systemImage: "bell.slash")
                            .font(.headline)
                        Text("Allow notifications in iOS Settings so Orchard can remind you to drink water.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Open iOS Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                DatePicker(
                    "Start",
                    selection: windowStartBinding,
                    displayedComponents: .hourAndMinute
                )

                DatePicker(
                    "End",
                    selection: windowEndBinding,
                    displayedComponents: .hourAndMinute
                )

                if !isWindowValid {
                    Text("End time must be after start time.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Reminder Window")
            } footer: {
                Text("Reminders are only scheduled inside this daily time window.")
            }

            Section {
                if dynamicTypeSize >= .accessibility1 {
                    Picker("Interval", selection: $settings.reminderIntervalMinutes) {
                        ForEach(Self.intervalOptions, id: \.minutes) { option in
                            Text(option.label).tag(option.minutes)
                        }
                    }
                    .pickerStyle(.navigationLink)
                } else {
                    Picker("Interval", selection: $settings.reminderIntervalMinutes) {
                        ForEach(Self.intervalOptions, id: \.minutes) { option in
                            Text(option.label).tag(option.minutes)
                        }
                    }
                }

                Toggle("Pause after reaching goal", isOn: $settings.pauseRemindersAfterGoal)
            } header: {
                Text("Schedule")
            } footer: {
                Text("When enabled, remaining reminders for today pause once you hit your daily target.")
            }

            #if DEBUG
            Section {
                Button("Send Test Reminder in 10 s") {
                    sendTestReminder()
                }
                if let debugStatusMessage {
                    Text(debugStatusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Developer")
            } footer: {
                Text("Schedules a one-off reminder in 10 seconds with quick-log and snooze actions.")
            }
            #endif
        }
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await reminderScheduler.refreshAuthorizationStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task {
                    await reminderScheduler.refreshAuthorizationStatus()
                    reminderScheduler.reschedule()
                }
            }
        }
    }

    private func handleToggleChange(_ enabled: Bool) {
        guard enabled else {
            settings.remindersEnabled = false
            reminderScheduler.reschedule()
            return
        }

        isRequestingPermission = true
        Task {
            defer { isRequestingPermission = false }
            let status = await reminderScheduler.refreshAuthorizationStatus()
            if status == .notDetermined {
                let granted = await reminderScheduler.requestAuthorization()
                settings.remindersEnabled = granted
            } else if ReminderScheduler.isAuthorizedStatus(status) {
                settings.remindersEnabled = true
            } else {
                settings.remindersEnabled = false
            }
            await reminderScheduler.rescheduleNow()
        }
    }

    private func dateFromMinutes(_ minutes: Int) -> Date {
        let clamped = min(max(minutes, 0), 1_439)
        let startOfDay = Calendar.current.startOfDay(for: .now)
        return Calendar.current.date(
            bySettingHour: clamped / 60,
            minute: clamped % 60,
            second: 0,
            of: startOfDay
        ) ?? startOfDay
    }

    private func minutesFromDate(_ date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        return min(max(minutes, 0), 1_439)
    }

    #if DEBUG
    private func sendTestReminder() {
        Task {
            let scheduled = await reminderScheduler.scheduleTestReminder(seconds: 10)
            if scheduled {
                debugStatusMessage = "Test reminder scheduled in 10 seconds."
            } else {
                debugStatusMessage = "Notification permission is denied. Enable notifications in iOS Settings."
            }
        }
    }
    #endif
}
