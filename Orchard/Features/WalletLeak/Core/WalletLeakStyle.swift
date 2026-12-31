import SwiftUI

/// A card's colours. All are dark enough for white text.
enum WalletLeakStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case graphite
    case navy
    case sky
    case teal
    case emerald
    case olive
    case gold
    case copper
    case crimson
    case rose
    case violet
    case plum

    var id: String { rawValue }

    var title: String {
        switch self {
        case .graphite: String(localized: "Graphite")
        case .navy: String(localized: "Navy")
        case .sky: String(localized: "Sky")
        case .teal: String(localized: "Teal")
        case .emerald: String(localized: "Emerald")
        case .olive: String(localized: "Olive")
        case .gold: String(localized: "Gold")
        case .copper: String(localized: "Copper")
        case .crimson: String(localized: "Crimson")
        case .rose: String(localized: "Rose")
        case .violet: String(localized: "Violet")
        case .plum: String(localized: "Plum")
        }
    }

    var gradient: LinearGradient {
        let (start, end) = hexColors
        return LinearGradient(
            colors: [start, end].map { Color(hexString: $0) ?? .black },
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var hexColors: (String, String) {
        switch self {
        case .graphite: ("#4A4A4F", "#1C1C1E")
        case .navy: ("#1E3A8A", "#0F1E4D")
        case .sky: ("#0369A1", "#0B3B5C")
        case .teal: ("#0F766E", "#083F3B")
        case .emerald: ("#047857", "#03402F")
        case .olive: ("#4D5D1A", "#2A330E")
        case .gold: ("#8A6414", "#4A3508")
        case .copper: ("#9A4A1C", "#52250C")
        case .crimson: ("#B91C1C", "#5F0E0E")
        case .rose: ("#BE185D", "#640C31")
        case .violet: ("#6D28D9", "#38146F")
        case .plum: ("#6B2160", "#380F32")
        }
    }
}
