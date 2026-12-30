import AppIntents
import Foundation
import SwiftData

enum VolumeUnitAppEnum: String, AppEnum, Sendable {
    case ml
    case flOz

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Volume Unit")

    static let caseDisplayRepresentations: [VolumeUnitAppEnum: DisplayRepresentation] = [
        .ml: "Milliliters (ml)",
        .flOz: "Fluid Ounces (fl oz)",
    ]

    var volumeUnit: VolumeUnit {
        switch self {
        case .ml: .ml
        case .flOz: .flOz
        }
    }

    init(_ unit: VolumeUnit) {
        switch unit {
        case .ml: self = .ml
        case .flOz: self = .flOz
        }
    }
}

struct PresetEntity: AppEntity, Sendable, Equatable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Drink Preset")
    static let defaultQuery = PresetEntityQuery()

    let id: UUID
    let name: String
    let amountML: Int
    let formattedAmount: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(formattedAmount)"
        )
    }

    init(id: UUID, name: String, amountML: Int, unit: VolumeUnit) {
        self.id = id
        self.name = name
        self.amountML = amountML
        self.formattedAmount = unit.format(milliliters: amountML)
    }
}

struct PresetEntityQuery: EnumerableEntityQuery, EntityStringQuery, Sendable {
    func entities(for identifiers: [UUID]) async throws -> [PresetEntity] {
        let all = await allEntitiesSafe()
        let idSet = Set(identifiers)
        return all.filter { idSet.contains($0.id) }
    }

    func allEntities() async throws -> [PresetEntity] {
        await allEntitiesSafe()
    }

    func entities(matching string: String) async throws -> [PresetEntity] {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = await allEntitiesSafe()
        guard !trimmed.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    func suggestedEntities() async throws -> [PresetEntity] {
        await allEntitiesSafe()
    }

    private func allEntitiesSafe() async -> [PresetEntity] {
        await MainActor.run {
            Self.fetchEntities(
                in: Persistence.shared.container.mainContext,
                unit: WatterySettings.shared.unit,
                seedIfNeeded: true
            )
        }
    }

    @MainActor
    static func fetchEntities(
        in context: ModelContext,
        unit: VolumeUnit,
        seedIfNeeded: Bool = false,
        defaults: UserDefaults = AppGroup.defaults
    ) -> [PresetEntity] {
        if seedIfNeeded {
            try? Persistence.seedDefaultsIfNeeded(in: context, defaults: defaults)
        }
        let descriptor = FetchDescriptor<Preset>(sortBy: [SortDescriptor(\.sortOrder)])
        let presets = (try? context.fetch(descriptor)) ?? []
        return presets.map {
            PresetEntity(
                id: $0.id,
                name: $0.name,
                amountML: $0.amountML,
                unit: unit
            )
        }
    }
}
