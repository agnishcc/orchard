import SwiftUI

struct HydrationSummaryCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.appAccentColor) private var accentColor

    let totalML: Int
    let targetML: Int
    let percentage: Double
    let percentageInteger: Int
    let remainingML: Int
    let surplusML: Int
    let unit: VolumeUnit
    var subtitle: String? = nil

    private var clampedProgress: Double {
        min(max(percentage, 0), 1)
    }

    private var isGoalReached: Bool {
        totalML >= targetML
    }

    private var ringSize: CGFloat {
        if dynamicTypeSize >= .accessibility2 { return 128 }
        if dynamicTypeSize >= .xxxLarge { return 114 }
        return 102
    }

    private var accessibilityDescription: String {
        let consumed = unit.format(milliliters: totalML)
        let target = unit.format(milliliters: targetML)
        let statusText: String
        if !isGoalReached {
            let remaining = unit.format(milliliters: remainingML)
            statusText = String(localized: "\(remaining) remaining")
        } else if surplusML == 0 {
            statusText = String(localized: "Goal reached")
        } else {
            let surplus = unit.format(milliliters: surplusML)
            statusText = String(localized: "Goal reached, \(surplus) over target")
        }
        let base = String(localized: "\(percentageInteger) percent, \(consumed) of \(target), \(statusText)")
        if let subtitle {
            return "\(subtitle), \(base)"
        }
        return base
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if dynamicTypeSize >= .accessibility1 {
                VStack(alignment: .leading, spacing: 14) {
                    progressRing
                    metricsColumn
                }
            } else {
                HStack(spacing: 18) {
                    progressRing
                    metricsColumn
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(18)
        .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Daily hydration progress"))
        .accessibilityValue(accessibilityDescription)
    }

    private var progressRing: some View {
        ZStack {
            Circle()
                .stroke(accentColor.opacity(0.16), lineWidth: 12)

            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(
                    isGoalReached ? Color.green : accentColor,
                    style: StrokeStyle(lineWidth: 12, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? .none : .snappy(duration: 0.45), value: clampedProgress)

            VStack(spacing: 1) {
                Text("\(percentageInteger)%")
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.55)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
        }
        .frame(width: ringSize, height: ringSize)
    }

    private var metricsColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(unit.format(milliliters: totalML))
                .font(.title.bold().monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(dynamicTypeSize >= .accessibility1 ? 2 : 1)
                .minimumScaleFactor(0.7)

            Text("of \(unit.format(milliliters: targetML))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            statusBadge
                .padding(.top, 2)
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        let badgeShape = RoundedRectangle(
            cornerRadius: dynamicTypeSize >= .xxxLarge ? 14 : 100,
            style: .continuous
        )

        if !isGoalReached {
            HStack(spacing: 5) {
                Image(systemName: "drop.fill")
                    .accessibilityHidden(true)
                Text("\(unit.format(milliliters: remainingML)) remaining")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(accentColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accentColor.opacity(0.13), in: badgeShape)
        } else {
            let label: String = surplusML == 0
                ? String(localized: "Goal reached")
                : String(localized: "Goal reached · +\(unit.format(milliliters: surplusML))")
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .accessibilityHidden(true)
                Text(label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.green)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.green.opacity(0.14), in: badgeShape)
        }
    }
}
