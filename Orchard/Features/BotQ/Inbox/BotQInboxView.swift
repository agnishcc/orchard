import SwiftUI

struct BotQInboxView: View {
    @Environment(BotQSettings.self) private var settings
    @Environment(BotQStore.self) private var store
    @Environment(BotQBotStore.self) private var bots
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var showingConnectionSheet = false

    var body: some View {
        NavigationStack {
            Group {
                if settings.connection == nil {
                    unconfiguredView
                } else {
                    botsList
                }
            }
            .navigationTitle("Inbox")
            .appSwitcherToolbar()
            .navigationDestination(for: String.self) { profileID in
                BotQBotInboxView(profileID: profileID)
            }
            .sheet(isPresented: $showingConnectionSheet) {
                BotQConnectionSheet()
            }
        }
    }

    private var unconfiguredView: some View {
        VStack(spacing: 20) {
            ContentUnavailableView {
                Label("Connect to BotQ", systemImage: "tray.2")
            } description: {
                Text("Add your BotQ server address and API token to see your bots and their messages.")
            } actions: {
                Button {
                    showingConnectionSheet = true
                } label: {
                    Text("Connect to BotQ")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 8)
                }
                .liquidGlassPrimary()
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private var totalPending: Int {
        bots.bots.reduce(0) { $0 + counts(of: $1).pending }
    }

    private var totalMessages: Int {
        bots.bots.reduce(0) { $0 + counts(of: $1).total }
    }

    private func counts(of bot: BotQBot) -> BotQInboxCounts {
        store.profile(for: bot.id)?.counts ?? .zero
    }

    private var botsList: some View {
        List {
            if let problem = bots.storageError {
                StorageProblemSection(
                    appName: MiniApp.botq.title,
                    error: problem,
                    retry: { bots.reload() },
                    startFresh: { try bots.setAsideDamagedFile() }
                )
            }
            summarySection
            botsSection
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await store.manualRefresh()
        }
    }

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                if dynamicTypeSize >= .accessibility1 {
                    VStack(alignment: .leading, spacing: 8) {
                        connectionPill
                        if let lastRefreshed = store.lastRefreshedAt {
                            Text("Updated \(lastRefreshed, style: .relative) ago")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        connectionPill
                        Spacer(minLength: 8)
                        if let lastRefreshed = store.lastRefreshedAt {
                            Text(lastRefreshed.formatted(date: .omitted, time: .shortened))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if dynamicTypeSize >= .accessibility1 {
                    VStack(alignment: .leading, spacing: 10) {
                        metricBlock(
                            value: "\(totalPending)",
                            label: String(localized: "Pending"),
                            highlighted: totalPending > 0
                        )
                        metricBlock(
                            value: "\(totalMessages)",
                            label: String(localized: "Messages"),
                            highlighted: false
                        )
                        metricBlock(
                            value: "\(bots.bots.count)",
                            label: String(localized: "Bots"),
                            highlighted: false
                        )
                    }
                } else {
                    HStack(spacing: 12) {
                        metricBlock(
                            value: "\(totalPending)",
                            label: String(localized: "Pending"),
                            highlighted: totalPending > 0
                        )
                        Divider()
                            .frame(height: 32)
                        metricBlock(
                            value: "\(totalMessages)",
                            label: String(localized: "Messages"),
                            highlighted: false
                        )
                        Divider()
                            .frame(height: 32)
                        metricBlock(
                            value: "\(bots.bots.count)",
                            label: String(localized: "Bots"),
                            highlighted: false
                        )
                    }
                }

                if let error = store.homeErrorMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button("Retry") {
                            Task {
                                await store.refreshHome(forceAvatars: false)
                            }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(16)
            .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
            .listRowInsets(EdgeInsets(top: 6, leading: 2, bottom: 6, trailing: 2))
            .listRowBackground(Color.clear)
        }
    }

    private var connectionPill: some View {
        let host = settings.connection?.displayHost ?? "botq"
        return HStack(spacing: 6) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(store.connectionHealth.shortLabel)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Text("·")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(host)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .liquidGlassCapsule(tint: statusDotColor.opacity(0.22))
    }

    private var statusDotColor: Color {
        switch store.connectionHealth {
        case .connected: .green
        case .checking: accentColor
        case .failed: .orange
        case .notConfigured: .secondary
        }
    }

    private func metricBlock(value: String, label: String, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(highlighted ? accentColor : .primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var botsSection: some View {
        Section {
            if bots.bots.isEmpty && store.isRefreshingProfiles {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Loading bots…")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else if bots.bots.isEmpty {
                ContentUnavailableView {
                    Label("No Bots Added", systemImage: "person.2.slash")
                } description: {
                    Text("Pull down to refresh, or add bots in Settings → BotQ → Bots.")
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } else {
                ForEach(bots.bots) { bot in
                    NavigationLink(value: bot.id) {
                        botRow(bot)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(String(localized: "Opens \(bot.name)'s inbox"))
                }
            }
        } header: {
            Text("Bots")
        } footer: {
            if !store.botsNotAdded.isEmpty {
                Text("\(store.botsNotAdded.count) more on the server. Add them in Settings → BotQ → Bots.")
            }
        }
    }

    @ViewBuilder
    private func botRow(_ bot: BotQBot) -> some View {
        if dynamicTypeSize >= .accessibility1 {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    BotQBotIconView(bot: bot, size: 52)
                    nameStack(bot)
                }
                countBadge(counts(of: bot))
            }
            .padding(.vertical, 4)
        } else {
            HStack(spacing: 12) {
                BotQBotIconView(bot: bot, size: 46)
                nameStack(bot)
                Spacer(minLength: 8)
                countBadge(counts(of: bot))
            }
            .padding(.vertical, 4)
        }
    }

    private func nameStack(_ bot: BotQBot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(bot.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                BotQBotTypeTag(type: store.botType(of: bot))
            }
            Text(subtitle(for: bot))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func subtitle(for bot: BotQBot) -> String {
        guard let profile = store.profile(for: bot.id) else {
            return store.connectionHealth.isConnected
                ? String(localized: "Not on the server")
                : "@\(bot.id)"
        }
        if let lastDate = profile.lastMessageDate {
            return String(localized: "Last message \(lastDate.formatted(.relative(presentation: .named)))")
        }
        if let model = profile.model, !model.isEmpty {
            return model
        }
        return "@\(bot.id)"
    }

    @ViewBuilder
    private func countBadge(_ counts: BotQInboxCounts) -> some View {
        if counts.pending > 0 {
            Text("\(counts.pending) pending")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(accentColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .liquidGlassCapsule(tint: accentColor.opacity(0.28))
        } else if counts.total > 0 {
            Text("\(counts.total)")
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color(.tertiarySystemFill), in: Capsule())
        } else {
            Text("Empty")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}
