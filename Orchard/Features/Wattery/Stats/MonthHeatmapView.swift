import SwiftUI

struct MonthHeatmapView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAccentColor) private var accentColor

    let year: Int
    let month: Int
    let cells: [MonthHeatmapCell]
    let unit: VolumeUnit
    let calendar: Calendar
    let today: HydrationDay
    let onSelectDay: (HydrationDay) -> Void

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return symbols }
        let startIndex = max(0, min(6, calendar.firstWeekday - 1))
        return Array(symbols[startIndex...] + symbols[..<startIndex])
    }

    private var leadingPlaceholderCount: Int {
        let firstDate = calendar.date(
            from: DateComponents(year: year, month: month, day: 1, hour: 12)
        ) ?? HydrationDay(year: year, month: month, day: 1).canonicalUTCDate
        let weekday = calendar.component(.weekday, from: firstDate)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { index, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                        .id("weekday-\(index)")
                }

                ForEach(0..<leadingPlaceholderCount, id: \.self) { index in
                    Color.clear
                        .frame(height: 36)
                        .accessibilityHidden(true)
                        .id("placeholder-\(index)")
                }

                ForEach(cells) { cell in
                    if cell.day <= today {
                        Button {
                            onSelectDay(cell.day)
                        } label: {
                            dayCellContent(cell)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(accessibilityLabel(for: cell))
                        .accessibilityHint(String(localized: "Opens day details"))
                    } else {
                        dayCellContent(cell)
                            .accessibilityLabel(accessibilityLabel(for: cell))
                    }
                }
            }

            legendRow
        }
        .padding(.vertical, 4)
    }

    private func dayCellContent(_ cell: MonthHeatmapCell) -> some View {
        let fill = cellFillColor(for: cell)
        let textColor = cellTextColor(for: cell)

        return Text("\(cell.day.day)")
            .font(.caption.monospacedDigit().weight(cell.day == today ? .bold : .medium))
            .foregroundStyle(textColor)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: LiquidGlassMetrics.tileCornerRadius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: LiquidGlassMetrics.tileCornerRadius, style: .continuous)
                    .strokeBorder(
                        cell.day == today
                            ? Color.primary
                            : Color.secondary.opacity(cell.percentOfTarget == nil ? (colorScheme == .dark ? 0.24 : 0.16) : 0),
                        lineWidth: cell.day == today ? 1.5 : 0.75
                    )
            )
    }

    private var legendRow: some View {
        HStack(spacing: 6) {
            Text("Less")
                .font(.caption2)
                .foregroundStyle(.secondary)

            legendSwatch(Color.secondary.opacity(colorScheme == .dark ? 0.18 : 0.11))
            legendSwatch(accentColor.opacity(colorScheme == .dark ? 0.28 : 0.22))
            legendSwatch(accentColor.opacity(colorScheme == .dark ? 0.56 : 0.52))
            legendSwatch(accentColor)

            Text("Goal")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heatmap legend from no intake to daily goal met")
    }

    private func legendSwatch(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color)
            .frame(width: 12, height: 12)
    }

    private func cellFillColor(for cell: MonthHeatmapCell) -> Color {
        guard let percent = cell.percentOfTarget else {
            return Color.clear
        }
        if percent <= 0 {
            return Color.secondary.opacity(colorScheme == .dark ? 0.18 : 0.11)
        }
        if percent < 0.5 {
            return accentColor.opacity(colorScheme == .dark ? 0.28 : 0.22)
        }
        if percent < 1.0 {
            return accentColor.opacity(colorScheme == .dark ? 0.56 : 0.52)
        }
        return accentColor
    }

    private func cellTextColor(for cell: MonthHeatmapCell) -> Color {
        guard let percent = cell.percentOfTarget else {
            return .secondary
        }
        guard percent >= 1.0 else {
            return .primary
        }
        return colorScheme == .dark
            ? Color(white: 0.08)
            : .white
    }

    private func accessibilityLabel(for cell: MonthHeatmapCell) -> String {
        let date = calendar.date(
            from: DateComponents(year: cell.day.year, month: cell.day.month, day: cell.day.day, hour: 12)
        ) ?? cell.day.canonicalUTCDate
        let dateString = date.formatted(date: .abbreviated, time: .omitted)

        guard let percent = cell.percentOfTarget else {
            return String(localized: "\(dateString), no data")
        }
        let pctInt = Int((percent * 100).rounded())
        let consumed = unit.format(milliliters: cell.totalML)
        if percent >= 1.0 {
            return String(localized: "\(dateString), \(consumed), \(pctInt) percent of target, goal met")
        }
        return String(localized: "\(dateString), \(consumed), \(pctInt) percent of target")
    }
}
