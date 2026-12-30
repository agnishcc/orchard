import AppIntents
import Foundation

enum CiggyIntentError: Error, CustomLocalizedStringResourceConvertible, Equatable {
    case failed(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .failed(let message): "\(message)"
        }
    }
}

struct LogCigaretteIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Cigarette"
    static let description = IntentDescription("Logs one cigarette now, at your current price.")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = try await Self.execute(store: CiggyStore.shared)
        return .result(value: text, dialog: IntentDialog("\(text)"))
    }

    @MainActor
    static func execute(store: CiggyStore, now: Date = .now, calendar: Calendar = .current) throws -> String {
        do {
            let previous = try store.loadedDocument().entries.first { $0.smokedAt <= now }
            try store.log(source: .shortcut, at: now)
            let today = CiggyStats(entries: store.entries, now: now, calendar: calendar).today.count
            let logged = String(localized: "Logged. \(today) today.")
            guard let previous else { return logged }
            let gap = ShortDuration.format(now.timeIntervalSince(previous.smokedAt))
            return logged + " " + String(localized: "\(gap) since the last one.")
        } catch {
            throw CiggyIntentError.failed(error.localizedDescription)
        }
    }
}
