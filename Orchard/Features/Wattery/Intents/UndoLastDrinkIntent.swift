import AppIntents
import Foundation

struct UndoLastDrinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Undo Last Drink"
    static let description = IntentDescription("Remove the most recently logged drink.")

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let dialogText = try await MainActor.run {
            try Self.execute(service: .shared, settings: .shared)
        }
        return .result(dialog: IntentDialog("\(dialogText)"))
    }

    @MainActor
    static func execute(
        service: HydrationService,
        settings: WatterySettings
    ) throws -> String {
        guard let removed = try service.undoLast() else {
            return String(localized: "No recent drink to undo.")
        }
        let formattedRemoved = settings.unit.format(milliliters: removed.amountML)
        return String(localized: "Removed \(formattedRemoved).")
    }
}
