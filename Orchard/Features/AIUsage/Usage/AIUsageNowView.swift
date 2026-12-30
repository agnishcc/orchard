import SwiftUI

struct AIUsageNowView: View {
    @Environment(AIUsageSettings.self) private var settings
    @Environment(AIUsageStore.self) private var store

    @State private var showingConnectionSheet = false

    var body: some View {
        NavigationStack {
            Group {
                if settings.connection == nil {
                    AIUsageNotConnectedView { showingConnectionSheet = true }
                } else {
                    list
                }
            }
            .navigationTitle(MiniApp.aiUsage.title)
            .appSwitcherToolbar()
            .toolbar {
                if store.isChecking {
                    ToolbarItem(placement: .topBarTrailing) {
                        ProgressView()
                            .accessibilityLabel("Checking providers")
                    }
                }
            }
            .sheet(isPresented: $showingConnectionSheet) {
                AIUsageConnectionSheet()
            }
            .task { await store.loadIfStale() }
        }
    }

    private var list: some View {
        // Redrawn each minute to keep the countdowns right.
        TimelineView(.everyMinute) { _ in
            List {
                if let message = store.errorMessage {
                    Section {
                        EmilyNotice(message: message) {
                            Task { await store.load() }
                        }
                    }
                }

                ForEach(store.providers) { provider in
                    AIUsageProviderSection(
                        provider: provider, showsRemaining: settings.showsRemaining, now: .now
                    )
                }

                if let report = store.report {
                    Section {
                    } footer: {
                        Text(footer(report))
                    }
                }
            }
        }
        .overlay {
            if store.report == nil && store.errorMessage == nil {
                ProgressView()
            }
        }
        .refreshable { await store.check() }
    }

    private func footer(_ report: AIUsageReport) -> String {
        var parts: [String] = []
        if let date = report.updatedDate {
            parts.append(String(localized: "Last checked \(date.formatted(date: .omitted, time: .shortened))."))
        }
        if let date = report.nextRefreshDate {
            parts.append(String(localized: "Next check \(date.formatted(date: .omitted, time: .shortened))."))
        }
        parts.append(
            store.canCheck
                ? String(localized: "Pull down to check now.")
                : String(localized: "To check on demand, use a token with the usage:refresh scope.")
        )
        return parts.joined(separator: " ")
    }
}

struct AIUsageNotConnectedView: View {
    let connect: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Not Connected", systemImage: MiniApp.aiUsage.systemImage)
        } description: {
            Text("Connect to your AI Usage server to see how much of each plan you've used.")
        } actions: {
            Button("Connect", action: connect)
                .liquidGlassPrimary()
        }
    }
}

private struct AIUsageProviderSection: View {
    @ScaledMetric(relativeTo: .footnote) private var headerIconSize: CGFloat = 18

    let provider: AIUsageProvider
    let showsRemaining: Bool
    let now: Date

    var body: some View {
        Section {
            if let problem = provider.problem {
                EmilyNotice(message: problem)
            }
            if provider.windows.isEmpty && provider.problem == nil {
                Text(provider.checkedDate == nil ? "Not checked yet" : "No limits reported")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(provider.windows.enumerated()), id: \.offset) { _, window in
                AIUsageWindowRow(window: window, showsRemaining: showsRemaining, now: now)
            }
        } header: {
            HStack(spacing: 8) {
                AIUsageProviderIconView(providerID: provider.id, size: headerIconSize)
                Text(provider.name)
            }
        } footer: {
            if !provider.subtitle.isEmpty {
                Text(provider.subtitle)
            }
        }
    }
}

private struct AIUsageWindowRow: View {
    @Environment(\.appAccentColor) private var accentColor

    let window: AIUsageWindow
    let showsRemaining: Bool
    let now: Date

    private var shown: Double {
        AIUsagePercent.shown(used: window.usedPercent, showsRemaining: showsRemaining)
    }

    private var color: Color {
        switch AIUsagePercent.level(used: window.usedPercent) {
        case .normal: accentColor
        case .high: .orange
        case .critical: .red
        }
    }

    private var resetText: String? {
        guard let date = window.resetDate else { return nil }
        let left = date.timeIntervalSince(now)
        return left > 0
            ? String(localized: "Resets in \(ShortDuration.format(left))")
            : String(localized: "Has reset since the last check")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.label)
                Spacer(minLength: 8)
                Text("\(AIUsagePercent.text(shown)) \(showsRemaining ? String(localized: "left") : String(localized: "used"))")
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            EmilyBar(fraction: shown / 100, color: color)
            if let resetText {
                Text(resetText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
