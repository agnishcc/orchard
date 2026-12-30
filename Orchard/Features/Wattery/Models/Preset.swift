import Foundation
import SwiftData

@Model
final class Preset {
    var id: UUID
    var name: String
    var amountML: Int
    var symbolName: String
    var sortOrder: Int
    var showOnToday: Bool

    init(
        id: UUID = UUID(),
        name: String,
        amountML: Int,
        symbolName: String = "drop.fill",
        sortOrder: Int = 0,
        showOnToday: Bool = true
    ) {
        self.id = id
        self.name = name
        self.amountML = amountML
        self.symbolName = symbolName
        self.sortOrder = sortOrder
        self.showOnToday = showOnToday
    }
}
