import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class TodayViewModel {
    struct LogOutcome: Equatable {
        let entryID: UUID
        let amountML: Int
        let reachedGoalFirstTime: Bool
    }

    private(set) var currentDay: HydrationDay
    private(set) var nextDayBoundary: Date
    private(set) var entries: [DrinkEntry] = []
    private(set) var targetML: Int = TargetResolver.defaultTargetML

    private(set) var undoMessage: String?
    private(set) var showUndoBanner: Bool = false

    @ObservationIgnored
    private let hydrationService: HydrationService

    @ObservationIgnored
    private let settings: WatterySettings

    @ObservationIgnored
    private let calendar: Calendar

    @ObservationIgnored
    private let undoDismissDuration: Duration

    @ObservationIgnored
    private var undoDismissTask: Task<Void, Never>?

    init(
        hydrationService: HydrationService,
        settings: WatterySettings,
        calendar: Calendar = .current,
        undoDismissDuration: Duration = .seconds(5),
        now: Date = .now
    ) {
        self.hydrationService = hydrationService
        self.settings = settings
        self.calendar = calendar
        self.undoDismissDuration = undoDismissDuration

        let dayCal = DayCalendar(dayStartHour: settings.dayStartHour, calendar: calendar)
        let today = dayCal.today(now: now)
        self.currentDay = today
        self.nextDayBoundary = dayCal.interval(for: today).end

        refresh(now: now)
    }

    var totalML: Int {
        entries.reduce(0) { $0 + $1.amountML }
    }

    var remainingML: Int {
        max(0, targetML - totalML)
    }

    var surplusML: Int {
        max(0, totalML - targetML)
    }

    var percentage: Double {
        guard targetML > 0 else { return 0 }
        return Double(totalML) / Double(targetML)
    }

    var percentageInteger: Int {
        Int((percentage * 100).rounded())
    }

    func willReachGoalFirstTime(adding amountML: Int) -> Bool {
        totalML < targetML && totalML + amountML >= targetML
    }

    func refresh(now: Date = .now) {
        let dayCal = DayCalendar(dayStartHour: settings.dayStartHour, calendar: calendar)
        let resolvedDay = dayCal.today(now: now)
        let interval = dayCal.interval(for: resolvedDay)

        currentDay = resolvedDay
        nextDayBoundary = interval.end

        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        entries = (try? hydrationService.context.fetch(descriptor)) ?? []
        targetML = (try? TargetResolver.target(for: resolvedDay, in: hydrationService.context))
            ?? TargetResolver.defaultTargetML
    }

    @discardableResult
    func log(
        amountML: Int,
        preset: Preset? = nil,
        now: Date = .now
    ) throws -> LogOutcome {
        refresh(now: now)
        let reachedGoal = willReachGoalFirstTime(adding: amountML)
        let entry = try hydrationService.add(
            amountML: amountML,
            at: now,
            preset: preset,
            source: .app
        )
        refresh(now: now)
        presentUndoBanner(amountML: entry.amountML)
        return LogOutcome(
            entryID: entry.id,
            amountML: entry.amountML,
            reachedGoalFirstTime: reachedGoal
        )
    }

    func update(entry: DrinkEntry, amountML: Int, timestamp: Date, now: Date = .now) throws {
        try hydrationService.update(entry: entry, amountML: amountML, timestamp: timestamp)
        refresh(now: now)
    }

    func delete(entry: DrinkEntry, now: Date = .now) throws {
        let deletingUndoTarget = (entry.id == hydrationService.lastLoggedEntryID)
        try hydrationService.delete(entry: entry)
        if deletingUndoTarget {
            dismissUndoBanner()
        }
        refresh(now: now)
    }

    @discardableResult
    func undoLast(now: Date = .now) throws -> DrinkEntry? {
        dismissUndoBanner()
        let removed = try hydrationService.undoLast()
        refresh(now: now)
        return removed
    }

    func dismissUndoBanner() {
        undoDismissTask?.cancel()
        undoDismissTask = nil
        showUndoBanner = false
        undoMessage = nil
    }

    func formattedUndoMessage(forMilliliters ml: Int) -> String {
        "+\(settings.unit.format(milliliters: ml))"
    }

    func updateUndoMessageIfVisible() {
        guard showUndoBanner,
              let id = hydrationService.lastLoggedEntryID,
              let entry = entries.first(where: { $0.id == id })
        else { return }
        undoMessage = formattedUndoMessage(forMilliliters: entry.amountML)
    }

    private func presentUndoBanner(amountML: Int) {
        undoDismissTask?.cancel()
        undoMessage = formattedUndoMessage(forMilliliters: amountML)
        showUndoBanner = true

        let duration = undoDismissDuration
        undoDismissTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.showUndoBanner = false
            self?.undoMessage = nil
        }
    }
}
