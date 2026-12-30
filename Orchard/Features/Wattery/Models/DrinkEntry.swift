import Foundation
import SwiftData

/// Origin of a logged drink entry.
enum DrinkSource: String, Codable, Sendable {
    case app
    case shortcut
    case notification
}

@Model
final class DrinkEntry {
    var id: UUID
    var timestamp: Date
    var amountML: Int
    var presetName: String?
    var presetID: UUID?
    var sourceRaw: String
    var healthSampleID: UUID?
    var healthSyncPending: Bool

    var source: DrinkSource {
        get { DrinkSource(rawValue: sourceRaw) ?? .app }
        set { sourceRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        amountML: Int,
        presetName: String? = nil,
        presetID: UUID? = nil,
        source: DrinkSource = .app,
        healthSampleID: UUID? = nil,
        healthSyncPending: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.amountML = amountML
        self.presetName = presetName
        self.presetID = presetID
        self.sourceRaw = source.rawValue
        self.healthSampleID = healthSampleID
        self.healthSyncPending = healthSyncPending
    }
}
