import AppIntents
import Foundation
import SwiftData

struct GetTodaysProgressIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Today's Progress"
    static let description = IntentDescription("Check today's consumed water, daily target, and remaining amount.")

    struct ProgressSnapshot: Equatable, Sendable {
        let consumedML: Int
        let targetML: Int
        let remainingML: Int
        let percentage: Int
        let dialog: String
    }

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let progress = try await MainActor.run {
            try Self.snapshot(service: .shared, settings: .shared)
        }
        return .result(value: progress.dialog, dialog: IntentDialog("\(progress.dialog)"))
    }

    @MainActor
    static func snapshot(
        service: HydrationService,
        settings: WatterySettings,
        now: Date = .now
    ) throws -> ProgressSnapshot {
        let dayCal = service.dayCalendar
        let today = dayCal.today(now: now)
        let interval = dayCal.interval(for: today)
        let start = interval.start
        let end = interval.end

        let descriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end }
        )
        let entries = try service.context.fetch(descriptor)
        let consumedML = entries.reduce(0) { $0 + $1.amountML }
        let targetML = try TargetResolver.target(for: today, in: service.context)
        let remainingML = max(0, targetML - consumedML)
        let percentage = targetML > 0
            ? Int(((Double(consumedML) / Double(targetML)) * 100).rounded())
            : 0

        let consumedText = settings.unit.format(milliliters: consumedML)
        let targetText = settings.unit.format(milliliters: targetML)

        let dialog: String
        if remainingML > 0 {
            let remainingText = settings.unit.format(milliliters: remainingML)
            dialog = String(localized: "You've had \(consumedText) of your \(targetText) goal (\(percentage)%). \(remainingText) remaining.")
        } else {
            dialog = String(localized: "You've had \(consumedText) of your \(targetText) goal (\(percentage)%). Daily goal reached!")
        }

        return ProgressSnapshot(
            consumedML: consumedML,
            targetML: targetML,
            remainingML: remainingML,
            percentage: percentage,
            dialog: dialog
        )
    }
}
