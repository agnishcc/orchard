import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(WatterySettings.self) private var settings
    @Environment(HydrationService.self) private var hydrationService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.appAccentColor) private var accentColor

    private struct DayRowModel: Identifiable, Hashable {
        let day: HydrationDay
        let totalML: Int
        let targetML: Int

        var id: Int { day.dayKey }
        var isMet: Bool { totalML >= targetML }
    }

    private struct MonthSectionModel: Identifiable {
        let id: Int
        let title: String
        let rows: [DayRowModel]
    }

    private static let pageSizeDays = 90

    @State private var sections: [MonthSectionModel] = []
    @State private var earliestDay: HydrationDay?
    @State private var loadedStartDay: HydrationDay?
    @State private var loadedDaysCount: Int = Self.pageSizeDays

    private var dayCalendar: DayCalendar {
        hydrationService.dayCalendar
    }

    private var hasEarlierDays: Bool {
        guard let earliestDay, let loadedStartDay else { return false }
        return loadedStartDay > earliestDay
    }

    var body: some View {
        NavigationStack {
            Group {
                if earliestDay == nil {
                    ContentUnavailableView {
                        Label("No History Yet", systemImage: "calendar")
                    } description: {
                        Text("Drinks you log will appear here grouped by day and month.")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
                } else {
                    List {
                        ForEach(sections) { section in
                            Section(section.title) {
                                ForEach(section.rows) { row in
                                    NavigationLink(value: row.day) {
                                        dayRow(row)
                                    }
                                }
                            }
                        }

                        if hasEarlierDays {
                            Section {
                                Button {
                                    loadEarlier()
                                } label: {
                                    HStack {
                                        Spacer()
                                        Text("Load Earlier")
                                            .fontWeight(.medium)
                                        Spacer()
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("History")
            .appSwitcherToolbar()
            .navigationDestination(for: HydrationDay.self) { day in
                DayDetailView(day: day)
            }
            .onAppear {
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

    private func dayRow(_ row: DayRowModel) -> some View {
        let progress = row.targetML > 0
            ? min(max(Double(row.totalML) / Double(row.targetML), 0), 1)
            : 0
        let dayLabel = formattedDayLabel(row.day)
        let consumedText = settings.unit.format(milliliters: row.totalML)
        let targetText = settings.unit.format(milliliters: row.targetML)
        let accessibilityValueText = row.isMet
            ? String(localized: "\(consumedText) of \(targetText), goal met")
            : String(localized: "\(consumedText) of \(targetText)")

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(accentColor.opacity(0.16), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        row.isMet ? Color.green : accentColor,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)

            if dynamicTypeSize >= .accessibility1 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dayLabel)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Text("Target \(targetText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(consumedText)
                            .font(.body.weight(.medium).monospacedDigit())
                            .foregroundStyle(row.totalML > 0 ? .primary : .secondary)

                        if row.isMet {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dayLabel)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Text("Target \(targetText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Text(consumedText)
                        .font(.body.weight(.medium).monospacedDigit())
                        .foregroundStyle(row.totalML > 0 ? .primary : .secondary)

                    if row.isMet {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dayLabel)
        .accessibilityValue(accessibilityValueText)
        .accessibilityHint(String(localized: "Opens day details"))
    }

    private func loadEarlier() {
        loadedDaysCount += Self.pageSizeDays
        refresh()
    }

    private func refresh() {
        let dayCal = dayCalendar
        let context = hydrationService.context

        var earliestDescriptor = FetchDescriptor<DrinkEntry>(
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        earliestDescriptor.fetchLimit = 1
        earliestDescriptor.propertiesToFetch = [\.timestamp]

        guard let earliestEntry = try? context.fetch(earliestDescriptor).first else {
            earliestDay = nil
            loadedStartDay = nil
            sections = []
            return
        }

        let today = dayCal.today()
        let firstDay = min(dayCal.day(for: earliestEntry.timestamp), today)
        earliestDay = firstDay

        let requestedStart = dayCal.addingDays(-(loadedDaysCount - 1), to: today)
        let windowStart = max(requestedStart, firstDay)
        loadedStartDay = windowStart

        let startDate = dayCal.interval(for: windowStart).start
        let endDate = dayCal.interval(for: today).end

        var entriesDescriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.timestamp >= startDate && $0.timestamp < endDate }
        )
        entriesDescriptor.propertiesToFetch = [\.timestamp, \.amountML]
        let fetchedEntries = (try? context.fetch(entriesDescriptor)) ?? []

        var dailyTotals: [HydrationDay: Int] = [:]
        for entry in fetchedEntries {
            let day = dayCal.day(for: entry.timestamp)
            dailyTotals[day, default: 0] += entry.amountML
        }

        let targetDescriptor = FetchDescriptor<TargetChange>(
            sortBy: [SortDescriptor(\.effectiveDayKey, order: .forward)]
        )
        let targetChanges = (try? context.fetch(targetDescriptor)) ?? []

        // Build rows newest-first and group into months in chronological order (newest month first).
        var builtSections: [MonthSectionModel] = []
        var currentSectionID: Int?
        var currentSectionTitle = ""
        var currentRows: [DayRowModel] = []

        var cursor = today
        while cursor >= windowStart {
            let sectionID = cursor.year * 100 + cursor.month
            if sectionID != currentSectionID {
                if let existingID = currentSectionID {
                    builtSections.append(
                        MonthSectionModel(id: existingID, title: currentSectionTitle, rows: currentRows)
                    )
                }
                currentSectionID = sectionID
                currentSectionTitle = formattedMonthTitle(year: cursor.year, month: cursor.month, calendar: dayCal.calendar)
                currentRows = []
            }

            let total = dailyTotals[cursor, default: 0]
            let target = TargetResolver.target(for: cursor, changes: targetChanges)
            currentRows.append(DayRowModel(day: cursor, totalML: total, targetML: target))

            if cursor == windowStart {
                break
            }
            cursor = dayCal.addingDays(-1, to: cursor)
        }

        if let existingID = currentSectionID {
            builtSections.append(
                MonthSectionModel(id: existingID, title: currentSectionTitle, rows: currentRows)
            )
        }

        sections = builtSections
    }

    private func formattedDayLabel(_ day: HydrationDay) -> String {
        let dayCal = dayCalendar
        let today = dayCal.today()
        if day == today {
            return String(localized: "Today")
        }
        if day == dayCal.addingDays(-1, to: today) {
            return String(localized: "Yesterday")
        }
        let noon = dayCal.calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        ) ?? day.canonicalUTCDate
        return noon.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private func formattedMonthTitle(year: Int, month: Int, calendar: Calendar) -> String {
        let date = calendar.date(from: DateComponents(year: year, month: month, day: 15, hour: 12))
            ?? HydrationDay(year: year, month: month, day: 1).canonicalUTCDate
        var style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .month(.wide)
            .year()
        style.locale = calendar.locale ?? .current
        return date.formatted(style)
    }
}
