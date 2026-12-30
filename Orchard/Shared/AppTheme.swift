import SwiftUI
import UIKit

enum AppTheme: String, CaseIterable, Codable, Sendable, Identifiable {
    case ocean
    case teal
    case indigo
    case mint
    case coral
    case amber
    case purple

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ocean: String(localized: "Ocean")
        case .teal: String(localized: "Teal")
        case .indigo: String(localized: "Indigo")
        case .mint: String(localized: "Mint")
        case .coral: String(localized: "Coral")
        case .amber: String(localized: "Amber")
        case .purple: String(localized: "Purple")
        }
    }

    var uiColor: UIColor {
        let light = lightRGB
        let dark = darkRGB
        return UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        }
    }

    var color: Color {
        Color(uiColor: uiColor)
    }

    private struct RGB: Sendable {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat

        init(hex: UInt32) {
            self.red = CGFloat((hex >> 16) & 0xFF) / 255
            self.green = CGFloat((hex >> 8) & 0xFF) / 255
            self.blue = CGFloat(hex & 0xFF) / 255
        }
    }

    private var lightRGB: RGB {
        switch self {
        case .ocean: RGB(hex: 0x0077CC)
        case .teal: RGB(hex: 0x0D9488)
        case .indigo: RGB(hex: 0x4F46E5)
        case .mint: RGB(hex: 0x059669)
        case .coral: RGB(hex: 0xE11D48)
        case .amber: RGB(hex: 0xD97706)
        case .purple: RGB(hex: 0x7C3AED)
        }
    }

    private var darkRGB: RGB {
        switch self {
        case .ocean: RGB(hex: 0x38BDF8)
        case .teal: RGB(hex: 0x2DD4BF)
        case .indigo: RGB(hex: 0x818CF8)
        case .mint: RGB(hex: 0x34D399)
        case .coral: RGB(hex: 0xFB7185)
        case .amber: RGB(hex: 0xFBBF24)
        case .purple: RGB(hex: 0xC084FC)
        }
    }
}

private struct AppAccentColorKey: EnvironmentKey {
    static let defaultValue: Color = AppTheme.ocean.color
}

extension EnvironmentValues {
    var appAccentColor: Color {
        get { self[AppAccentColorKey.self] }
        set { self[AppAccentColorKey.self] = newValue }
    }
}

extension View {
    func appAccent(_ theme: AppTheme) -> some View {
        tint(theme.color)
            .environment(\.appAccentColor, theme.color)
    }
}
