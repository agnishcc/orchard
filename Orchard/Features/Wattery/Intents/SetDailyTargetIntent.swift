import AppIntents
import Foundation

struct SetDailyTargetIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Daily Target"
    static let description = IntentDescription("Update your daily water target starting today.")

    @Parameter(title: "Target Amount")
    var amount: Double

    @Parameter(title: "Unit")
    var unit: VolumeUnitAppEnum?

    init() {}

    init(amount: Double, unit: VolumeUnitAppEnum? = nil) {
        self.amount = amount
        self.unit = unit
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let dialogText = try await MainActor.run {
            try Self.execute(
                amount: amount,
                unit: unit,
                service: .shared,
                settings: .shared
            )
        }
        return .result(dialog: IntentDialog("\(dialogText)"))
    }

    @MainActor
    static func execute(
        amount: Double,
        unit: VolumeUnitAppEnum?,
        service: HydrationService,
        settings: WatterySettings,
        now: Date = .now
    ) throws -> String {
        let effectiveUnit = unit?.volumeUnit ?? settings.unit
        guard amount.isFinite, amount > 0 else {
            throw WatteryIntentError.invalidTargetAmount(
                maxFormatted: effectiveUnit.format(milliliters: HydrationValidation.maxTargetML)
            )
        }
        let targetML = effectiveUnit.toMilliliters(amount)
        guard targetML > 0, targetML <= HydrationValidation.maxTargetML else {
            throw WatteryIntentError.invalidTargetAmount(
                maxFormatted: effectiveUnit.format(milliliters: HydrationValidation.maxTargetML)
            )
        }

        try service.setDailyTarget(targetML, now: now)
        let formattedTarget = settings.unit.format(milliliters: targetML)
        return String(localized: "Daily target set to \(formattedTarget).")
    }
}
