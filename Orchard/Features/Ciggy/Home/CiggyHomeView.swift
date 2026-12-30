import Charts
import SwiftUI
import UIKit

struct CiggyHomeView: View {
    private enum ChartKind: String, CaseIterable, Identifiable {
        case daily
        case weekly

        var id: String { rawValue }

        var title: String {
            switch self {
            case .daily: String(localized: "Daily")
            case .weekly: String(localized: "Weekly")
            }
        }
    }

    @Environment(CiggyStore.self) private var store
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var chartKind: ChartKind = .daily
    @State private var errorMessage: String?

    private var showsSpending: Bool {
        store.pricePaise != nil || store.entries.contains { $0.pricePaise != nil }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let problem = store.storageError {
                    List {
                        StorageProblemSection(
                            appName: MiniApp.ciggy.title,
                            error: problem,
                            retry: { store.reload() },
                            startFresh: { try store.setAsideDamagedFile() }
                        )
                    }
                } else {
                    ScrollView {
                        // Redrawn each minute, so the last-one time and the day stay right.
                        TimelineView(.everyMinute) { _ in
                            // The timeline's own date is the start of the minute, which
                            // would leave out one logged since then.
                            let now = Date.now
                            content(CiggyStats(entries: store.entries, now: now), now: now)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                    .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle(MiniApp.ciggy.title)
            .appSwitcherToolbar()
            .alert(
                "Couldn't Log",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func content(_ stats: CiggyStats, now: Date) -> some View {
        VStack(spacing: 16) {
            todayCard(stats)
            lastCard(stats, now: now)
            tiles(stats)
            chartCard(stats)
        }
    }

    private func todayCard(_ stats: CiggyStats) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text("Today")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(stats.today.count)")
                    .font(.system(size: 72, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accentColor)
                    .contentTransition(.numericText())
                if showsSpending {
                    Text("\(CiggyPrice.format(stats.today.spentPaise)) spent")
                        .font(.headline)
                        .monospacedDigit()
                }
                Text("\(stats.yesterday.count) yesterday")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            Button(action: log) {
                Label("Log Cigarette", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .liquidGlassPrimary()
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .contentCard()
    }

    private func lastCard(_ stats: CiggyStats, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Last Cigarette")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let last = stats.lastSmokedAt {
                Text("\(ShortDuration.format(now.timeIntervalSince(last))) ago")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                Text(last.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("None logged yet")
                    .font(.title3.weight(.semibold))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentCard()
        .accessibilityElement(children: .combine)
    }

    private func tiles(_ stats: CiggyStats) -> some View {
        let layout = dynamicTypeSize >= .accessibility1
            ? AnyLayout(VStackLayout(spacing: 16))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return layout {
            tile(
                "This Week",
                value: "\(stats.thisWeek.count)",
                lines: [
                    showsSpending ? String(localized: "\(CiggyPrice.format(stats.thisWeek.spentPaise)) spent") : nil,
                    String(localized: "\(stats.lastWeek.count) last week"),
                ].compactMap { $0 }
            )
            tile(
                "Daily Average",
                value: stats.dailyAverage.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "–",
                lines: [
                    stats.dailyAverage == nil
                        ? String(localized: "After one full day")
                        : String(localized: "Last 7 full days"),
                ]
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ title: LocalizedStringKey, value: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title.weight(.semibold))
                .monospacedDigit()
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentCard()
        .accessibilityElement(children: .combine)
    }

    private func chartCard(_ stats: CiggyStats) -> some View {
        let buckets = chartKind == .daily ? stats.days : stats.weeks
        return VStack(alignment: .leading, spacing: 16) {
            Picker("Chart", selection: $chartKind) {
                ForEach(ChartKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            Chart(buckets) { bucket in
                BarMark(
                    x: .value("Period", label(for: bucket)),
                    y: .value("Cigarettes", bucket.count)
                )
                .foregroundStyle(bucket.id == buckets.last?.id ? accentColor : accentColor.opacity(0.45))
                .cornerRadius(4)
                .annotation(position: .top) {
                    Text("\(bucket.count)")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(accessibilityLabel(for: bucket))
                .accessibilityValue(CiggyFormat.count(bucket.count))
            }
            .chartYAxis(.hidden)
            .frame(height: 180)

            if chartKind == .weekly {
                Text("Each bar is labelled with the day its week starts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .contentCard()
    }

    private func label(for bucket: CiggyStats.Bucket) -> String {
        switch chartKind {
        case .daily: bucket.start.formatted(.dateTime.weekday(.abbreviated))
        case .weekly: bucket.start.formatted(.dateTime.day().month(.defaultDigits))
        }
    }

    private func accessibilityLabel(for bucket: CiggyStats.Bucket) -> String {
        let date = bucket.start.formatted(date: .abbreviated, time: .omitted)
        return chartKind == .daily ? date : String(localized: "Week of \(date)")
    }

    private func log() {
        do {
            _ = try withAnimation { try store.log(source: .app) }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
