import Foundation
import SwiftData

final class Persistence: Sendable {
    static let defaultPresetsSeededKey = "wattery.defaultPresetsSeeded"

    static let schema = Schema([
        DrinkEntry.self,
        Preset.self,
        TargetChange.self,
    ])

    static let shared = Persistence()

    let container: ModelContainer

    private init() {
        let url = Self.storeURL()
        let configuration = ModelConfiguration(
            "Wattery",
            schema: Self.schema,
            url: url,
            cloudKitDatabase: .none
        )
        do {
            self.container = try ModelContainer(for: Self.schema, configurations: [configuration])
        } catch {
            fatalError("Failed to initialize Wattery ModelContainer at \(url): \(error)")
        }
    }

    /// Creates an isolated in-memory `ModelContainer` for tests and previews.
    static func inMemory() throws -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Resolves the store file URL inside the App Group container, falling back to Application Support if unavailable.
    static func storeURL(fileManager: FileManager = .default) -> URL {
        let baseDirectory = fileManager.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.id)
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let directory = baseDirectory.appendingPathComponent("Wattery", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("wattery.store")
    }

    /// Seeds default presets (Glass 250 ml, Bottle 500 ml) on first launch only.
    @MainActor
    static func seedDefaultsIfNeeded(
        in context: ModelContext,
        defaults: UserDefaults = AppGroup.defaults
    ) throws {
        guard !defaults.bool(forKey: defaultPresetsSeededKey) else {
            return
        }

        let existingCount = try context.fetchCount(FetchDescriptor<Preset>())
        if existingCount == 0 {
            context.insert(
                Preset(
                    name: String(localized: "Glass"),
                    amountML: 250,
                    symbolName: "drop.fill",
                    sortOrder: 0,
                    showOnToday: true
                )
            )
            context.insert(
                Preset(
                    name: String(localized: "Bottle"),
                    amountML: 500,
                    symbolName: "waterbottle.fill",
                    sortOrder: 1,
                    showOnToday: true
                )
            )
            try context.save()
        }

        defaults.set(true, forKey: defaultPresetsSeededKey)
    }
}
