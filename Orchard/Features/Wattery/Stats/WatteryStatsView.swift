import Charts
import SwiftData
import SwiftUI

struct WatteryStatsView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(HydrationService.self) private var hydrationService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.appAccentColor) private var accentColor

    @State private var periodKind: StatsPeriodKind = .week
    @State private var periodOffset: Int = 0
    @State private var firstEverDay: HydrationDay?
    @State private var result: PeriodStatsResult?
    @State private var heatmapCells: [MonthHeatmapCell] = []
    @State private var selectedDay: HydrationDay?
    @State private var cachedStreaks: CachedStreaks?

    private struct CachedStreaks {
        let revision: Int
        let dayStartHour: Int
        let today: HydrationDay
        let summary: StreakSummary
    }

    private var dayCalendar: DayCalendar {
        hydrationService.dayCalendar
    }

    private var currentPeriod: StatsPeriod {
        let base = StatsPeriod.current(kind: periodKind, dayCalendar: dayCalendar)
        return base.shifted(by: periodOffset, calendar: dayCalendar.calendar)
    }

    private var today: HydrationDay {
        dayCalendar.today()
    }

    var body: some View {
        NavigationStack {
            Group {
                if firstEverDay == nil {
                    ContentUnavailableView {
                        Label("No Stats Yet", systemImage: "chart.bar")
                    } description: {
                        Text("Log your first drink on Today to start tracking trends, streaks, and patterns.")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            periodControlsSection

                            if let result {
                                if result.entryCount == 0 {
                                    ContentUnavailableView {
                                        Label("No Drinks in This Period", systemImage: "calendar")
                                    } description: {
                                        Text("No drinks were logged during \(currentPeriod.formattedTitle(calendar: dayCalendar.calendar)).")
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 24)
                                    .padding(.horizontal, 16)
                                    .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
                                } else {
                                    summarySection(result)
                                    intakeChartSection(result)

                                    if periodKind == .month {
                                        VStack(alignment: .leading, spacing: 10) {
                                            sectionTitle("Month Heatmap")

                                            MonthHeatmapView(
                                                year: currentPeriod.startDay.year,
                                                month: currentPeriod.startDay.month,
                                                cells: heatmapCells,
                                                unit: settings.unit,
                                                calendar: dayCalendar.calendar,
                                                today: today
                                            ) { day in
                                                selectedDay = day
                                            }
                                            .padding(16)
                                            .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
                                        }
                                    }

                                    patternsSection(result)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Stats")
            .appSwitcherToolbar()
            .navigationDestination(item: $selectedDay) { day in
                DayDetailView(day: day)
            }
            .onAppear {
                refresh()
            }
            .onChange(of: periodKind) { _, _ in
                periodOffset = 0
                refresh()
            }
            .onChange(of: periodOffset) { _, _ in
                refresh()
            }
            .onChange(of: hydrationService.changeRevision) { _, _ in
                refresh()
            }
            .onChange(of: settings.dayStartHour) { _, _ in
                refresh()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    refresh()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                refresh()
            }
        }
    }

    // MARK: - Sections

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private var periodControlsSection: some View {
        VStack(spacing: 12) {
            Picker("Period", selection: $periodKind) {
                ForEach(StatsPeriodKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            LiquidGlassContainer(spacing: 8) {
                HStack {
                    let canAdvance = currentPeriod.canAdvance(today: today, calendar: dayCalendar.calendar)

                    Button {
                        periodOffset -= 1
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                            .liquidGlassCircle(interactive: true)
                    }
                    .buttonStyle(LiquidGlassPressStyle())
                    .accessibilityLabel(previousPeriodAccessibilityLabel)

                    Spacer()

                    Text(currentPeriod.formattedTitle(calendar: dayCalendar.calendar))
                        .font(.headline)
                        .multilineTextAlignment(.center)

                    Spacer()

                    Button {
                        periodOffset += 1
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(canAdvance ? .primary : .tertiary)
                            .frame(width: 44, height: 44)
                            .liquidGlassCircle(interactive: canAdvance)
                    }
                    .buttonStyle(LiquidGlassPressStyle())
                    .disabled(!canAdvance)
                    .accessibilityLabel(nextPeriodAccessibilityLabel)
                }
            }
        }
    }

    private var previousPeriodAccessibilityLabel: String {
        switch periodKind {
        case .week: String(localized: "Previous week")
        case .month: String(localized: "Previous month")
        case .year: String(localized: "Previous year")
        }
    }

    private var nextPeriodAccessibilityLabel: String {
        switch periodKind {
        case .week: String(localized: "Next week")
        case .month: String(localized: "Next month")
        case .year: String(localized: "Next year")
        }
    }

    private var summaryColumns: [GridItem] {
        if dynamicTypeSize >= .xxLarge {
            return [GridItem(.flexible(), spacing: 12)]
        }
        return [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
        ]
    }

    private func summarySection(_ result: PeriodStatsResult) -> some View {
        let hitRatePct = Int((result.goalHitRate * 100).rounded())
        let drinksDetail = result.entryCount == 1
            ? String(localized: "\(result.entryCount) drink")
            : String(localized: "\(result.entryCount) drinks")

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Summary")

            LazyVGrid(columns: summaryColumns, alignment: .leading, spacing: 12) {
                metricCard(
                    title: String(localized: "Daily Average"),
                    symbol: "drop.fill",
                    value: settings.unit.format(milliliters: Int(result.averagePerDayML.rounded())),
                    detail: comparisonText(result.changeVsPreviousPeriod)
                )

                metricCard(
                    title: String(localized: "Total Volume"),
                    symbol: "sum",
                    value: settings.unit.format(milliliters: result.totalVolumeML),
                    detail: drinksDetail
                )

                metricCard(
                    title: String(localized: "Goal Hit Rate"),
                    symbol: "target",
                    value: "\(hitRatePct)%",
                    detail: String(localized: "\(result.metDaysCount) of \(result.eligibleDaysCount) days")
                )

                metricCard(
                    title: String(localized: "Streaks"),
                    symbol: "flame.fill",
                    value: String(localized: "\(result.currentStreak)d current"),
                    detail: String(localized: "Best \(result.bestStreak)d")
                )
            }
        }
    }

    private func metricCard(title: String, symbol: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
                Text(title)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.7)
                .lineLimit(dynamicTypeSize >= .xxLarge ? 2 : 1)
                .fixedSize(horizontal: false, vertical: true)

            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
        .accessibilityElement(children: .combine)
    }

    private func intakeChartSection(_ result: PeriodStatsResult) -> some View {
        let targetValue = settings.unit.convert(milliliters: result.referenceTargetML)

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle(periodKind == .year ? "Monthly Daily Average" : "Daily Intake")

            Group {
                switch result.series {
                case .daily(let points):
                    if periodKind == .week {
                        Chart {
                            ForEach(points) { point in
                                BarMark(
                                    x: .value("Day", noonDate(for: point.day), unit: .day),
                                    y: .value("Intake", settings.unit.convert(milliliters: point.totalML))
                                )
                                .foregroundStyle(point.met ? accentColor : Color.secondary.opacity(0.45))
                                .cornerRadius(4)
                            }

                            RuleMark(y: .value("Target", targetValue))
                                .foregroundStyle(.secondary)
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day)) {
                                AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
                            }
                        }
                    } else {
                        Chart {
                            ForEach(points) { point in
                                BarMark(
                                    x: .value("Day", point.day.day),
                                    y: .value("Intake", settings.unit.convert(milliliters: point.totalML))
                                )
                                .foregroundStyle(point.met ? accentColor : Color.secondary.opacity(0.45))
                                .cornerRadius(2)
                            }

                            RuleMark(y: .value("Target", targetValue))
                                .foregroundStyle(.secondary)
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        .chartXScale(domain: 1...max(points.count, 28))
                        .chartXAxis {
                            AxisMarks(values: [1, 5, 10, 15, 20, 25, 30]) { _ in
                                AxisGridLine()
                                AxisValueLabel()
                            }
                        }
                    }

                case .monthly(let months):
                    Chart {
                        ForEach(months) { point in
                            let monthDate = noonDate(for: HydrationDay(year: point.year, month: point.month, day: 15))
                            let metMonth = point.eligibleDays > 0 && point.averagePerDayML >= Double(point.targetML)
                            BarMark(
                                x: .value("Month", monthDate, unit: .month),
                                y: .value("Daily Average", settings.unit.convert(milliliters: point.averagePerDayML))
                            )
                            .foregroundStyle(metMonth ? accentColor : Color.secondary.opacity(0.45))
                            .cornerRadius(4)
                        }

                        RuleMark(y: .value("Target", targetValue))
                            .foregroundStyle(.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month)) {
                            AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                        }
                    }
                }
            }
            .chartYAxisLabel(settings.unit.symbol)
            .frame(height: 210)
            .padding(16)
            .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(intakeChartAccessibilityLabel)
            .accessibilityValue(intakeChartAccessibilityValue(result))
        }
    }

    private func patternsSection(_ result: PeriodStatsResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Patterns")

            VStack(alignment: .leading, spacing: 10) {
                Text("Hourly Pattern")
                    .font(.subheadline.weight(.semibold))

                Chart(result.hourlyHistogram) { bucket in
                    BarMark(
                        x: .value("Hour", bucket.hour),
                        y: .value("Volume", settings.unit.convert(milliliters: bucket.totalML))
                    )
                    .foregroundStyle(accentColor.opacity(0.85))
                    .cornerRadius(2)
                }
                .chartXScale(domain: 0...23)
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18]) { value in
                        AxisGridLine()
                        if let hour = value.as(Int.self) {
                            AxisValueLabel(shortHourLabel(hour))
                        }
                    }
                }
                .chartYAxisLabel(settings.unit.symbol)
                .frame(height: 150)
            }
            .padding(16)
            .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Hourly pattern chart"))
            .accessibilityValue(hourlyChartAccessibilityValue(result))

            VStack(spacing: 0) {
                patternRow(
                    title: "Typical First Drink",
                    symbol: "sunrise.fill"
                ) {
                    if let first = result.typicalFirstDrink {
                        Text(first.date(calendar: dayCalendar.calendar).formatted(date: .omitted, time: .shortened))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    } else {
                        Text("—")
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)

                Divider().padding(.leading, 40)

                patternRow(
                    title: "Typical Last Drink",
                    symbol: "moon.stars.fill"
                ) {
                    if let last = result.typicalLastDrink {
                        Text(last.date(calendar: dayCalendar.calendar).formatted(date: .omitted, time: .shortened))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    } else {
                        Text("—")
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)

                Divider().padding(.leading, 40)

                if let bestDay = result.bestDay {
                    Button {
                        selectedDay = bestDay.day
                    } label: {
                        patternRow(
                            title: "Best Day",
                            symbol: "trophy.fill"
                        ) {
                            HStack(spacing: 6) {
                                VStack(alignment: dynamicTypeSize >= .accessibility1 ? .leading : .trailing, spacing: 2) {
                                    Text(settings.unit.format(milliliters: bestDay.totalML))
                                        .monospacedDigit()
                                        .foregroundStyle(.primary)
                                    Text(noonDate(for: bestDay.day).formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(String(localized: "Opens day details"))
                } else {
                    patternRow(
                        title: "Best Day",
                        symbol: "trophy.fill"
                    ) {
                        Text("—")
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }

                Divider().padding(.leading, 40)

                patternRow(
                    title: "Most-Used Preset",
                    symbol: "drop.circle.fill"
                ) {
                    if let preset = result.mostUsedPreset {
                        let sharePct = Int((preset.volumeShare * 100).rounded())
                        VStack(alignment: dynamicTypeSize >= .accessibility1 ? .leading : .trailing, spacing: 2) {
                            Text(preset.name)
                                .foregroundStyle(.primary)
                            Text("\(preset.count)× · \(sharePct)% of volume")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("None")
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
        }
    }

    private func patternRow<Value: View>(
        title: LocalizedStringKey,
        symbol: String,
        @ViewBuilder value: () -> Value
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accentColor)
                .frame(width: 24)
                .accessibilityHidden(true)

            if dynamicTypeSize >= .accessibility1 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    value()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                value()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    // MARK: - Data loading

    private func refresh() {
        let dayCal = dayCalendar
        let context = hydrationService.context
        let currentToday = dayCal.today()

        var earliestDescriptor = FetchDescriptor<DrinkEntry>(
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        earliestDescriptor.fetchLimit = 1
        earliestDescriptor.propertiesToFetch = [\.timestamp]

        guard let earliestEntry = try? context.fetch(earliestDescriptor).first else {
            firstEverDay = nil
            result = nil
            heatmapCells = []
            cachedStreaks = nil
            return
        }

        let firstDay = min(dayCal.day(for: earliestEntry.timestamp), currentToday)
        firstEverDay = firstDay

        let targetDescriptor = FetchDescriptor<TargetChange>(
            sortBy: [SortDescriptor(\.effectiveDayKey, order: .forward)]
        )
        let targetChanges = (try? context.fetch(targetDescriptor)) ?? []
        let targetRecords = targetChanges.map(TargetChangeRecord.init)

        let streaks = resolveStreaks(
            revision: hydrationService.changeRevision,
            dayCal: dayCal,
            today: currentToday,
            firstDay: firstDay,
            targetRecords: targetRecords,
            context: context
        )

        let period = currentPeriod
        let periodInterval = period.dateInterval(dayCalendar: dayCal)
        let pStart = periodInterval.start
        let pEnd = periodInterval.end

        var currentDescriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp >= pStart && $0.timestamp < pEnd }
        )
        currentDescriptor.propertiesToFetch = [\.timestamp, \.amountML, \.presetName, \.presetID]
        let currentEntries = ((try? context.fetch(currentDescriptor)) ?? []).map(StatsEntryRecord.init)

        let prevPeriod = period.shifted(by: -1, calendar: dayCal.calendar)
        let prevInterval = prevPeriod.dateInterval(dayCalendar: dayCal)
        let prevStart = prevInterval.start
        let prevEnd = prevInterval.end

        var prevDescriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp >= prevStart && $0.timestamp < prevEnd }
        )
        prevDescriptor.propertiesToFetch = [\.timestamp, \.amountML]
        let prevEntries = ((try? context.fetch(prevDescriptor)) ?? []).map(StatsEntryRecord.init)

        let computed = StatsEngine.computePeriodStats(
            period: period,
            entries: currentEntries,
            previousPeriodEntries: prevEntries,
            precomputedStreaks: streaks,
            targetChanges: targetRecords,
            dayCalendar: dayCal,
            firstEverDay: firstDay
        )
        result = computed

        if periodKind == .month {
            heatmapCells = StatsEngine.computeMonthHeatmap(
                year: period.startDay.year,
                month: period.startDay.month,
                entries: currentEntries,
                targetChanges: targetRecords,
                dayCalendar: dayCal,
                firstEverDay: firstDay
            )
        } else {
            heatmapCells = []
        }
    }

    private func resolveStreaks(
        revision: Int,
        dayCal: DayCalendar,
        today: HydrationDay,
        firstDay: HydrationDay,
        targetRecords: [TargetChangeRecord],
        context: ModelContext
    ) -> StreakSummary {
        if let cachedStreaks,
           cachedStreaks.revision == revision,
           cachedStreaks.dayStartHour == dayCal.dayStartHour,
           cachedStreaks.today == today {
            return cachedStreaks.summary
        }

        var descriptor = FetchDescriptor<DrinkEntry>()
        descriptor.propertiesToFetch = [\.timestamp, \.amountML]
        let allLightweight = (try? context.fetch(descriptor)) ?? []

        var dailyTotals: [HydrationDay: Int] = [:]
        for entry in allLightweight {
            let day = dayCal.day(for: entry.timestamp)
            if day <= today {
                dailyTotals[day, default: 0] += entry.amountML
            }
        }

        let summary = StatsEngine.computeStreaks(
            dailyTotals: dailyTotals,
            targetChanges: targetRecords,
            dayCalendar: dayCal,
            firstEverDay: firstDay
        )
        cachedStreaks = CachedStreaks(
            revision: revision,
            dayStartHour: dayCal.dayStartHour,
            today: today,
            summary: summary
        )
        return summary
    }

    // MARK: - Formatting helpers

    private var intakeChartAccessibilityLabel: String {
        periodKind == .year
            ? String(localized: "Monthly daily average chart")
            : String(localized: "Daily intake chart")
    }

    private func intakeChartAccessibilityValue(_ result: PeriodStatsResult) -> String {
        let total = settings.unit.format(milliliters: result.totalVolumeML)
        let average = settings.unit.format(milliliters: Int(result.averagePerDayML.rounded()))
        let target = settings.unit.format(milliliters: result.referenceTargetML)
        let hitRatePct = Int((result.goalHitRate * 100).rounded())

        var parts = [
            String(localized: "Total \(total)"),
            String(localized: "Daily average \(average)"),
            String(localized: "Target \(target)"),
            String(localized: "Goal hit rate \(hitRatePct) percent"),
        ]

        if let bestDay = result.bestDay {
            let bestAmount = settings.unit.format(milliliters: bestDay.totalML)
            let bestDate = noonDate(for: bestDay.day).formatted(date: .abbreviated, time: .omitted)
            parts.append(String(localized: "Peak day \(bestDate) with \(bestAmount)"))
        }

        return parts.joined(separator: ", ")
    }

    private func hourlyChartAccessibilityValue(_ result: PeriodStatsResult) -> String {
        guard let peak = result.hourlyHistogram.filter({ $0.totalML > 0 }).max(by: {
            if $0.totalML != $1.totalML { return $0.totalML < $1.totalML }
            return $0.hour > $1.hour
        }) else {
            return String(localized: "No hourly intake data")
        }

        let hourDate = dayCalendar.calendar.date(bySettingHour: peak.hour, minute: 0, second: 0, of: .now) ?? .now
        let hourText = hourDate.formatted(date: .omitted, time: .shortened)
        let peakAmount = settings.unit.format(milliliters: peak.totalML)
        let total = settings.unit.format(milliliters: result.totalVolumeML)
        return String(localized: "Peak hour \(hourText) with \(peakAmount), total \(total)")
    }

    private func comparisonText(_ comparison: PeriodComparison?) -> String {
        guard let comparison else {
            return String(localized: "No prior period")
        }
        let deltaML = Int(comparison.deltaPerDayML.rounded())
        let sign = deltaML > 0 ? "+" : (deltaML < 0 ? "-" : "")
        let formattedDelta = "\(sign)\(settings.unit.format(milliliters: abs(deltaML)))"

        if let pct = comparison.percentageChange {
            let pctInt = Int((pct * 100).rounded())
            let pctSign = pctInt > 0 ? "+" : ""
            return String(localized: "\(pctSign)\(pctInt)% (\(formattedDelta)) vs prev")
        }
        return String(localized: "\(formattedDelta) vs prev")
    }

    private func noonDate(for day: HydrationDay) -> Date {
        dayCalendar.calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        ) ?? day.canonicalUTCDate
    }

    private func shortHourLabel(_ hour: Int) -> String {
        let date = dayCalendar.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(.dateTime.hour(.defaultDigits(amPM: .narrow)))
    }
}
