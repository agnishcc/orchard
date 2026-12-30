import SwiftUI
import UIKit

struct EmilyThemeSettingsView: View {
    @Environment(EmilySettings.self) private var settings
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
                    miniAvatar
                    previewDetails
                }
            } else {
                HStack(spacing: 16) {
                    miniAvatar
                    previewDetails
                }
            }
        }

        previewContent
            .padding(.vertical, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Theme preview: \(settings.theme.title)"))
    }

    private var miniAvatar: some View {
        ZStack {
            Circle()
                .fill(accentColor.opacity(0.18))
            Image(systemName: MiniApp.emily.systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(accentColor)
        }
        .frame(width: 54, height: 54)
        .overlay(
            Circle()
                .strokeBorder(accentColor.opacity(0.28), lineWidth: 1)
        )
    }

    private var previewDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(settings.theme.title)
                .font(.headline)
                .foregroundStyle(.primary)

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(.green)
                        .frame(width: 7, height: 7)
                    Text("Connected")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .liquidGlassCapsule(tint: Color.green.opacity(0.22))

                HStack(spacing: 4) {
                    Text(EmilyMoney.format(150_000))
                        .monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(accentColor)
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
