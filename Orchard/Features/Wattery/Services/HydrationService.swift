import Foundation
import Observation
import SwiftData

@MainActor
protocol HealthSyncing: AnyObject {
    func entryAdded(_ entry: DrinkEntry)
    func entryUpdated(_ entry: DrinkEntry)
    func entryDeleted(healthSampleID: UUID?)
}

@MainActor
protocol ReminderScheduling: AnyObject {
    func reschedule()
}

@MainActor
final class NoOpHealthSync: HealthSyncing {
    func entryAdded(_ entry: DrinkEntry) {}
    func entryUpdated(_ entry: DrinkEntry) {}
    func entryDeleted(healthSampleID: UUID?) {}
}

@MainActor
final class NoOpReminderScheduler: ReminderScheduling {
    func reschedule() {}
}

enum HydrationServiceError: LocalizedError, Equatable {
    case invalidAmount
    case invalidTarget

    var errorDescription: String? {
        switch self {
        case .invalidAmount:
            String(localized: "Drink amount must be greater than zero.")
        case .invalidTarget:
            String(localized: "Daily target must be greater than zero.")
        }
    }
}

/// Single write path for all drink and daily-target mutations.
@MainActor
@Observable
final class HydrationService {
    static let shared = HydrationService(
        context: Persistence.shared.container.mainContext,
        settings: .shared,
        healthSync: HealthSync.shared,
        reminderScheduler: ReminderScheduler.shared
    )

    @ObservationIgnored
    let context: ModelContext

    @ObservationIgnored
    private let settings: WatterySettings

    @ObservationIgnored
    private let calendar: Calendar

    @ObservationIgnored
    var healthSync: any HealthSyncing

    @ObservationIgnored
    var reminderScheduler: any ReminderScheduling

    /// Incremented after every committed mutation so observers can refresh immediately.
    private(set) var changeRevision: Int = 0

    /// Identifier of the most recently logged entry eligible for undo.
    private(set) var lastLoggedEntryID: UUID?

    init(
        context: ModelContext,
        settings: WatterySettings,
        healthSync: any HealthSyncing = NoOpHealthSync(),
        reminderScheduler: any ReminderScheduling = NoOpReminderScheduler(),
        calendar: Calendar = .current
    ) {
        self.context = context
        self.settings = settings
        self.healthSync = healthSync
        self.reminderScheduler = reminderScheduler
        self.calendar = calendar
    }

    var dayCalendar: DayCalendar {
        DayCalendar(dayStartHour: settings.dayStartHour, calendar: calendar)
    }

    @discardableResult
    func add(
        amountML: Int,
        at timestamp: Date = .now,
        preset: Preset? = nil,
        source: DrinkSource = .app
    ) throws -> DrinkEntry {
        guard amountML > 0 else {
            throw HydrationServiceError.invalidAmount
        }

        let entry = DrinkEntry(
            timestamp: timestamp,
            amountML: amountML,
            presetName: preset?.name,
            presetID: preset?.id,
            source: source
        )
        context.insert(entry)
        try context.save()

        lastLoggedEntryID = entry.id
        changeRevision += 1
        healthSync.entryAdded(entry)
        reminderScheduler.reschedule()
        return entry
    }

    func update(
        entry: DrinkEntry,
        amountML: Int,
        timestamp: Date
    ) throws {
        guard amountML > 0 else {
            throw HydrationServiceError.invalidAmount
        }

        entry.amountML = amountML
        entry.timestamp = timestamp
        try context.save()

        changeRevision += 1
        healthSync.entryUpdated(entry)
        reminderScheduler.reschedule()
    }

    func delete(entry: DrinkEntry) throws {
        let deletedID = entry.id
        let sampleID = entry.healthSampleID
        context.delete(entry)
        try context.save()

        if lastLoggedEntryID == deletedID {
            lastLoggedEntryID = nil
        }
        changeRevision += 1
        healthSync.entryDeleted(healthSampleID: sampleID)
        reminderScheduler.reschedule()
    }

    @discardableResult
    func undoLast() throws -> DrinkEntry? {
        guard let targetID = lastLoggedEntryID else {
            return nil
        }
        lastLoggedEntryID = nil

        var descriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1

        guard let entry = try context.fetch(descriptor).first else {
            return nil
        }

        let sampleID = entry.healthSampleID
        context.delete(entry)
        try context.save()

        changeRevision += 1
        healthSync.entryDeleted(healthSampleID: sampleID)
        reminderScheduler.reschedule()
        return entry
    }

    func setDailyTarget(_ targetML: Int, now: Date = .now) throws {
        guard targetML > 0 else {
            throw HydrationServiceError.invalidTarget
        }

        try TargetResolver.setTargetForToday(
            targetML,
            calendar: dayCalendar,
            now: now,
            in: context
        )
        changeRevision += 1
        reminderScheduler.reschedule()
    }

    /// Notifies observers after a batch change committed through the shared `ModelContext`.
    func notifyDataChanged() {
        lastLoggedEntryID = nil
        changeRevision += 1
        reminderScheduler.reschedule()
    }
}
