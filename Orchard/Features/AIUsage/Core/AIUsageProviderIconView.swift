import SwiftUI
import UIKit

/// Renders an AI Usage provider's icon: custom image if set, else bundled mark, else fallback symbol.
struct AIUsageProviderIconView: View {
    @Environment(AIUsageSettings.self) private var settings
    @Environment(AIUsageIconStore.self) private var icons

    let providerID: String
    var size: CGFloat = 20
    var styleOverride: AIUsageIconStyle?
    var unsavedCustomImage: UIImage?
    var useDefaultOnly = false

    private var style: AIUsageIconStyle {
        styleOverride ?? settings.iconStyle
    }

    private var customImage: UIImage? {
        if useDefaultOnly { return nil }
        return unsavedCustomImage ?? icons.customImage(for: providerID)
    }

    var body: some View {
        Group {
            if let customImage {
                Image(uiImage: customImage)
                    .resizable()
                    .renderingMode(.original)
                    .interpolation(.high)
                    .scaledToFill()
                    .saturation(style == .monochrome ? 0 : 1)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            } else if let assetName = AIUsageBundledIcon.assetName(for: providerID, style: style) {
                Image(assetName)
                    .resizable()
                    .renderingMode(style == .monochrome ? .template : .original)
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "cpu")
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Renders a pre-sized UIImage suitable for SwiftUI Picker menus, which ignore SwiftUI frame modifiers.
@MainActor
enum AIUsageProviderMenuIcon {
    static func image(
        providerID: String,
        style: AIUsageIconStyle,
        customImage: UIImage?,
        colorScheme: ColorScheme,
        size: CGFloat = 20
    ) -> UIImage? {
        if let customImage {
            let rendered = renderRounded(customImage, size: size, grayscale: style == .monochrome)
            return rendered.withRenderingMode(.alwaysOriginal)
        }

        if let assetName = AIUsageBundledIcon.assetName(for: providerID, style: style) {
            let traits = UITraitCollection(
                userInterfaceStyle: colorScheme == .dark ? .dark : .light
            )
            guard let source = UIImage(named: assetName, in: .main, compatibleWith: traits) else {
                return nil
            }
            let rendered = renderFitted(source, size: size)
            return rendered.withRenderingMode(style == .monochrome ? .alwaysTemplate : .alwaysOriginal)
        }

        let config = UIImage.SymbolConfiguration(pointSize: size * 0.8, weight: .medium)
        return UIImage(systemName: "cpu", withConfiguration: config)
    }

    private static func renderFitted(_ image: UIImage, size: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let canvas = CGSize(width: size, height: size)
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            let aspect = image.size.width > 0 && image.size.height > 0
                ? min(size / image.size.width, size / image.size.height)
                : 1
            let drawSize = CGSize(width: image.size.width * aspect, height: image.size.height * aspect)
            let origin = CGPoint(x: (size - drawSize.width) / 2, y: (size - drawSize.height) / 2)
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
    }

    private static func renderRounded(_ image: UIImage, size: CGFloat, grayscale: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let canvas = CGSize(width: size, height: size)
        let rounded = UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            let bounds = CGRect(origin: .zero, size: canvas)
            UIBezierPath(roundedRect: bounds, cornerRadius: size * 0.24).addClip()
            let aspect = image.size.width > 0 && image.size.height > 0
                ? max(size / image.size.width, size / image.size.height)
                : 1
            let drawSize = CGSize(width: image.size.width * aspect, height: image.size.height * aspect)
            let origin = CGPoint(x: (size - drawSize.width) / 2, y: (size - drawSize.height) / 2)
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
        guard grayscale, let cgImage = rounded.cgImage else { return rounded }
        let width = cgImage.width
        let height = cgImage.height
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return rounded
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let grayImage = context.makeImage() else { return rounded }
        // Preserve rounded alpha mask from `rounded` by clipping again on draw.
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            let bounds = CGRect(origin: .zero, size: canvas)
            UIBezierPath(roundedRect: bounds, cornerRadius: size * 0.24).addClip()
            UIImage(cgImage: grayImage, scale: rounded.scale, orientation: .up).draw(in: bounds)
        }
    }
}
