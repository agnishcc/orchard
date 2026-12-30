import Foundation

enum WeightUnit: String, CaseIterable, Identifiable, Sendable {
    case kg
    case lb

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .kg: "kg"
        case .lb: "lb"
        }
    }

    func toKilograms(_ value: Double) -> Double {
        switch self {
        case .kg: value
        case .lb: value * 0.45359237
        }
    }

    func fromKilograms(_ kg: Double) -> Double {
        switch self {
        case .kg: kg
        case .lb: kg / 0.45359237
        }
    }
}

enum HydrationValidation {
    static let maxDrinkML = 5_000
    static let maxTargetML = 10_000
    static let mlPerKilogram = 33.0

    enum ValidationResult: Equatable, Sendable {
        case valid(Int)
        case empty
        case invalidNumber
        case exceedsMaximum(maxML: Int)

        var milliliters: Int? {
            if case .valid(let ml) = self { return ml }
            return nil
        }

        func errorMessage(unit: VolumeUnit, locale: Locale = .current) -> String? {
            switch self {
            case .valid:
                return nil
            case .empty:
                return String(localized: "Enter an amount.")
            case .invalidNumber:
                return String(localized: "Enter a valid number greater than 0.")
            case .exceedsMaximum(let maxML):
                let formattedMax = unit.format(milliliters: maxML, locale: locale)
                return String(localized: "Enter \(formattedMax) or less.")
            }
        }
    }

    static func validateDrinkAmount(
        _ input: String,
        unit: VolumeUnit,
        locale: Locale = .current
    ) -> ValidationResult {
        validateAmount(input, unit: unit, maxML: maxDrinkML, locale: locale)
    }

    static func validateTargetAmount(
        _ input: String,
        unit: VolumeUnit,
        locale: Locale = .current
    ) -> ValidationResult {
        validateAmount(input, unit: unit, maxML: maxTargetML, locale: locale)
    }

    static func validateAmount(
        _ input: String,
        unit: VolumeUnit,
        maxML: Int,
        locale: Locale = .current
    ) -> ValidationResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard let ml = unit.parseToMilliliters(trimmed, locale: locale) else {
            return .invalidNumber
        }
        guard ml <= maxML else {
            return .exceedsMaximum(maxML: maxML)
        }
        return .valid(ml)
    }

    static func editableString(
        forMilliliters ml: Int,
        unit: VolumeUnit,
        locale: Locale = .current
    ) -> String {
        switch unit {
        case .ml:
            return "\(ml)"
        case .flOz:
            let display = unit.displayValue(fromMilliliters: ml)
            if display.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(display))"
            }
            return display.formatted(
                .number
                    .precision(.fractionLength(1))
                    .grouping(.never)
                    .locale(locale)
            )
        }
    }

    static func editableWeightString(
        forKilograms kg: Double,
        unit: WeightUnit,
        locale: Locale = .current
    ) -> String {
        let value = unit.fromKilograms(kg)
        let rounded = (value * 10).rounded() / 10
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(rounded))"
        }
        return rounded.formatted(
            .number
                .precision(.fractionLength(1))
                .grouping(.never)
                .locale(locale)
        )
    }

    static func suggestedTargetML(bodyMassKg kg: Double) -> Int? {
        guard kg.isFinite, kg > 0, kg < 1_000 else {
            return nil
        }
        let rawML = kg * mlPerKilogram
        let roundedTo50 = Int((rawML / 50.0).rounded()) * 50
        return min(max(roundedTo50, 50), maxTargetML)
    }

    static func suggestedTargetML(
        weightInput: String,
        weightUnit: WeightUnit,
        locale: Locale = .current
    ) -> Int? {
        guard let weight = VolumeUnit.ml.parseToExactMilliliters(weightInput, locale: locale),
              weight > 0,
              weight < 1_000
        else {
            return nil
        }
        return suggestedTargetML(bodyMassKg: weightUnit.toKilograms(weight))
    }
}
