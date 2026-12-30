import SwiftUI
import UIKit

struct WatteryThemeSettingsView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Form {
            Section("Preview") {
                previewRow
            }

            Section("Accent Color") {
                ForEach(AppTheme.allCases) { theme in
                    let isSelected = settings.theme == theme
                    Button {
                        selectTheme(theme)
                    } label: {
                        HStack(spacing: 14) {
                            Circle()
                                .fill(theme.color)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.75)
                                )
                                .accessibilityHidden(true)

                            Text(theme.title)
                                .foregroundStyle(.primary)

                            Spacer(minLength: 8)

                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(accentColor)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(theme.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .navigationTitle("Theme")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var previewRow: some View {
        let previewContent = Group {
            if dynamicTypeSize >= .accessibility1 {
                VStack(alignment: .leading, spacing: 12) {
                    miniRing
                    previewDetails
                }
            } else {
                HStack(spacing: 16) {
                    miniRing
                    previewDetails
                }
            }
        }

        previewContent
            .padding(.vertical, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Theme preview: \(settings.theme.title)"))
    }

    private var miniRing: some View {
        ZStack {
            Circle()
                .stroke(accentColor.opacity(0.16), lineWidth: 8)

            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(
                    accentColor,
                    style: StrokeStyle(lineWidth: 8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            Text("\(72)%")
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(width: 58, height: 58)
    }

    private var previewDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(settings.theme.title)
                .font(.headline)
                .foregroundStyle(.primary)

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "drop.fill")
                    Text(settings.unit.format(milliliters: 1_800))
                        .monospacedDigit()
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(accentColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(accentColor.opacity(0.13), in: Capsule())

                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .foregroundStyle(accentColor)
                    Text(settings.unit.format(milliliters: 250))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .liquidGlassCapsule(tint: accentColor.opacity(0.35))
            }
        }
    }

    private func selectTheme(_ theme: AppTheme) {
        guard settings.theme != theme else { return }
        settings.theme = theme
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
