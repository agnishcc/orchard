import Foundation

/// Supported volume display and input units.
/// Stored values across the app are always whole milliliters.
enum VolumeUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case ml
    case flOz

    static let mlPerFluidOunce: Double = 29.5735

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .ml: "ml"
        case .flOz: "fl oz"
        }
    }

    /// Converts whole milliliters into this unit without rounding.
    func convert(milliliters: Int) -> Double {
        convert(milliliters: Double(milliliters))
    }

    /// Converts milliliters into this unit without rounding.
    func convert(milliliters: Double) -> Double {
        switch self {
        case .ml:
            milliliters
        case .flOz:
            milliliters / Self.mlPerFluidOunce
        }
    }

    /// Converts a value in this unit into whole milliliters.
    func toMilliliters(_ value: Double) -> Int {
        switch self {
        case .ml:
            Int(value.rounded())
        case .flOz:
            Int((value * Self.mlPerFluidOunce).rounded())
        }
    }

    /// Returns the display-rounded value in this unit (whole ml; nearest 0.5 fl oz).
    func displayValue(fromMilliliters milliliters: Int) -> Double {
        switch self {
        case .ml:
            return Double(milliliters)
        case .flOz:
            let raw = convert(milliliters: milliliters)
            let rounded = (raw * 2).rounded() / 2
            return rounded == 0 ? 0 : rounded
        }
    }

    /// Formats whole milliliters in this unit (e.g. "250 ml", "8.5 fl oz", "8 fl oz").
    func format(milliliters: Int, locale: Locale = .current) -> String {
        switch self {
        case .ml:
            return "\(milliliters) \(symbol)"
        case .flOz:
            let rounded = displayValue(fromMilliliters: milliliters)
            if rounded.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(rounded)) \(symbol)"
            }
            let number = rounded.formatted(
                .number
                    .precision(.fractionLength(1))
                    .grouping(.never)
                    .locale(locale)
            )
            return "\(number) \(symbol)"
        }
    }

    /// Parses user input in this unit into whole milliliters, returning `nil` if invalid or <= 0.
    func parseToMilliliters(_ input: String, locale: Locale = .current) -> Int? {
        guard let value = parseNumericValue(input, locale: locale), value > 0 else {
            return nil
        }
        let ml = toMilliliters(value)
        return ml > 0 ? ml : nil
    }

    /// Parses user input in this unit into exact `Double` milliliters, returning `nil` if invalid or <= 0.
    func parseToExactMilliliters(_ input: String, locale: Locale = .current) -> Double? {
        guard let value = parseNumericValue(input, locale: locale), value > 0 else {
            return nil
        }
        let ml: Double = switch self {
        case .ml: value
        case .flOz: value * Self.mlPerFluidOunce
        }
        return ml > 0 && ml.isFinite ? ml : nil
    }

    private func parseNumericValue(_ input: String, locale: Locale) -> Double? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let allowedCharacters = CharacterSet(charactersIn: "0123456789.,+-")
        guard trimmed.unicodeScalars.allSatisfy({ allowedCharacters.contains($0) }) else {
            return nil
        }

        let hasDot = trimmed.contains(".")
        let hasComma = trimmed.contains(",")
        let localeDecimal = locale.decimalSeparator ?? "."

        if hasDot && hasComma {
            return parseWithNumberFormatter(trimmed, locale: locale)
        }

        if hasComma {
            if localeDecimal == "," {
                return parseStrictDecimal(trimmed.replacingOccurrences(of: ",", with: "."))
            }
            if isGroupedInteger(trimmed, separator: ",") {
                return parseWithNumberFormatter(trimmed, locale: locale)
            }
            return parseStrictDecimal(trimmed.replacingOccurrences(of: ",", with: "."))
        }

        if hasDot {
            if localeDecimal != ".", isGroupedInteger(trimmed, separator: ".") {
                return parseWithNumberFormatter(trimmed, locale: locale)
            }
            return parseStrictDecimal(trimmed)
        }

        return parseStrictDecimal(trimmed)
    }

    private func parseStrictDecimal(_ normalized: String) -> Double? {
        guard let value = Double(normalized), value.isFinite else {
            return nil
        }
        return value
    }

    private func parseWithNumberFormatter(_ string: String, locale: Locale) -> Double? {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.isLenient = false
        guard let number = formatter.number(from: string) else {
            return nil
        }
        let value = number.doubleValue
        return value.isFinite ? value : nil
    }

    private func isGroupedInteger(_ string: String, separator: Character) -> Bool {
        let unsigned = string.hasPrefix("+") || string.hasPrefix("-") ? String(string.dropFirst()) : string
        let parts = unsigned.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count >= 2,
              let first = parts.first,
              (1...3).contains(first.count),
              first.allSatisfy(\.isNumber)
        else {
            return false
        }
        return parts.dropFirst().allSatisfy { $0.count == 3 && $0.allSatisfy(\.isNumber) }
    }
}
