import AppIntents
import Foundation
import SwiftData

enum WatteryIntentError: Error, CustomLocalizedStringResourceConvertible, Equatable {
    case invalidDrinkAmount(maxFormatted: String)
    case invalidTargetAmount(maxFormatted: String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .invalidDrinkAmount(let maxFormatted):
            "Enter a drink amount greater than 0 and up to \(maxFormatted)."
        case .invalidTargetAmount(let maxFormatted):
            "Enter a daily target greater than 0 and up to \(maxFormatted)."
        }
    }
}

struct LogWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Water"
    static let description = IntentDescription("Log a drink preset or custom water volume.")

    @Parameter(title: "Preset")
    var preset: PresetEntity?

    @Parameter(title: "Amount")
    var amount: Double?

    @Parameter(title: "Unit")
    var unit: VolumeUnitAppEnum?

    init() {}

    init(preset: PresetEntity? = nil, amount: Double? = nil, unit: VolumeUnitAppEnum? = nil) {
        self.preset = preset
        self.amount = amount
        self.unit = unit
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        if preset == nil && amount == nil {
            throw $amount.needsValueError("How much water would you like to log?")
        }
        let dialogText = try await MainActor.run {
            try Self.execute(
                preset: preset,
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
        preset: PresetEntity?,
        amount: Double?,
        unit: VolumeUnitAppEnum?,
        service: HydrationService,
        settings: WatterySettings,
        now: Date = .now
    ) throws -> String {
        let loggedEntry: DrinkEntry

        if let preset {
            let presetID = preset.id
            var descriptor = FetchDescriptor<Preset>(predicate: #Predicate { $0.id == presetID })
            descriptor.fetchLimit = 1
            let fetchedPreset = try? service.context.fetch(descriptor).first
            let ml = fetchedPreset?.amountML ?? preset.amountML
            guard ml > 0, ml <= HydrationValidation.maxDrinkML else {
                throw WatteryIntentError.invalidDrinkAmount(
                    maxFormatted: settings.unit.format(milliliters: HydrationValidation.maxDrinkML)
                )
            }
            loggedEntry = try service.add(
                amountML: ml,
                at: now,
                preset: fetchedPreset,
                source: .shortcut
            )
        } else if let amount {
            let effectiveUnit = unit?.volumeUnit ?? settings.unit
            guard amount.isFinite, amount > 0 else {
                throw WatteryIntentError.invalidDrinkAmount(
                    maxFormatted: effectiveUnit.format(milliliters: HydrationValidation.maxDrinkML)
                )
            }
            let ml = effectiveUnit.toMilliliters(amount)
            guard ml > 0, ml <= HydrationValidation.maxDrinkML else {
                throw WatteryIntentError.invalidDrinkAmount(
                    maxFormatted: effectiveUnit.format(milliliters: HydrationValidation.maxDrinkML)
                )
            }
            loggedEntry = try service.add(
                amountML: ml,
                at: now,
                preset: nil,
                source: .shortcut
            )
        } else {
            throw WatteryIntentError.invalidDrinkAmount(
                maxFormatted: settings.unit.format(milliliters: HydrationValidation.maxDrinkML)
            )
        }

        let progress = try GetTodaysProgressIntent.snapshot(
            service: service,
            settings: settings,
            now: now
        )
        let loggedFormatted = settings.unit.format(milliliters: loggedEntry.amountML)
        let totalFormatted = settings.unit.format(milliliters: progress.consumedML)
        return String(localized: "Logged \(loggedFormatted). Today's total is \(totalFormatted) (\(progress.percentage)% of your goal).")
    }
}
