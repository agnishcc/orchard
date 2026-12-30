import SwiftUI
import UIKit

struct BotQBotInboxView: View {
    @Environment(BotQStore.self) private var store
    @Environment(BotQBotStore.self) private var bots
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let profileID: String

    @State private var selectedFilter: BotQInboxFilter = .all
    @State private var showingComposeSheet = false
    @State private var selectedMessage: BotQMessage?
    @State private var actionErrorMessage: String?
    @State private var toastMessage: String?

    private var bot: BotQBot {
        bots.displayBot(for: profileID)
    }

    private var counts: BotQInboxCounts {
        store.profile(for: profileID)?.counts ?? .zero
    }

    /// The server refuses messages to bots it doesn't know.
    private var canSend: Bool {
        store.botType(of: bot) != .unregistered
    }

    private var messages: [BotQMessage] {
        store.messages(for: profileID)
    }

    var body: some View {
        List {
            headerSection
            filterSection
            messagesSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(bot.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingComposeSheet = true
                } label: {
                    Label("New Message", systemImage: "square.and.pencil")
                }
                .disabled(!canSend)
            }
        }
        .refreshable {
            await store.refreshInbox(profileID: profileID, filter: selectedFilter)
        }
        .task(id: selectedFilter) {
            store.setActiveInbox(profileID: profileID, filter: selectedFilter)
            await store.refreshInbox(profileID: profileID, filter: selectedFilter)
        }
        .onDisappear {
            store.setActiveInbox(profileID: nil)
        }
        .sheet(isPresented: $showingComposeSheet) {
            BotQComposeSheet(bot: bot) { created in
                showToast(String(localized: "Sent to \(bot.name) (#\(created.id))"))
            }
        }
        .sheet(item: $selectedMessage) { message in
            BotQMessageDetailSheet(
                bot: bot,
                message: message,
                onMarkedDone: { updated in
                    selectedMessage = updated
                    showToast(String(localized: "Marked #\(updated.id) done"))
                },
                onDeleted: { deletedID in
                    selectedMessage = nil
                    showToast(String(localized: "Deleted message #\(deletedID)"))
                }
            )
        }
        .alert(
            "Action Failed",
            isPresented: Binding(
                get: { actionErrorMessage != nil },
                set: { if !$0 { actionErrorMessage = nil } }
            ),
            actions: {
                Button("OK", role: .cancel) { actionErrorMessage = nil }
            },
            message: {
                Text(actionErrorMessage ?? "")
            }
        )
        .safeAreaInset(edge: .bottom) {
            toastBanner
        }
        .animation(reduceMotion ? .none : .snappy(duration: 0.25), value: toastMessage)
    }

    private var headerSection: some View {
        Section {
            HStack(spacing: 14) {
                BotQBotIconView(
                    bot: bot,
                    size: dynamicTypeSize >= .accessibility1 ? 60 : 54
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(bot.name)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text("@\(bot.id)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        countPill(
                            text: String(localized: "\(counts.pending) pending"),
                            tint: counts.pending > 0 ? accentColor : .secondary
                        )
                        countPill(
                            text: String(localized: "\(counts.done) done"),
                            tint: .green
                        )
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 0)
            }
            .padding(14)
            .contentCard(cornerRadius: LiquidGlassMetrics.cardCornerRadius)
            .listRowInsets(EdgeInsets(top: 6, leading: 2, bottom: 4, trailing: 2))
            .listRowBackground(Color.clear)
        }
    }

    private func countPill(text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.13), in: Capsule())
    }

    private var filterSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                LiquidGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(BotQInboxFilter.allCases) { filter in
                            let isSelected = selectedFilter == filter
                            Button {
                                guard selectedFilter != filter else { return }
                                selectedFilter = filter
                                UISelectionFeedbackGenerator().selectionChanged()
                            } label: {
                                Text(filterLabel(filter))
                                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? accentColor : .primary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .liquidGlassCapsule(
                                        interactive: true,
                                        tint: isSelected ? accentColor.opacity(0.32) : nil
                                    )
                            }
                            .buttonStyle(LiquidGlassPressStyle())
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 4)
                }
            }
            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
            .listRowBackground(Color.clear)
        }
    }

    private func filterLabel(_ filter: BotQInboxFilter) -> String {
        switch filter {
        case .all:
            return counts.total > 0 ? "\(filter.title) (\(counts.total))" : filter.title
        case .pending:
            return counts.pending > 0 ? "\(filter.title) (\(counts.pending))" : filter.title
        case .done:
            return counts.done > 0 ? "\(filter.title) (\(counts.done))" : filter.title
        case .dead:
            return counts.dead > 0 ? "\(filter.title) (\(counts.dead))" : filter.title
        }
    }

    private var messagesSection: some View {
        Section("Messages") {
            if let error = store.inboxError(for: profileID), messages.isEmpty {
                ContentUnavailableView {
                    Label("Couldn't Load Inbox", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") {
                        Task {
                            await store.refreshInbox(profileID: profileID, filter: selectedFilter)
                        }
                    }
                    .liquidGlassSecondary()
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } else if store.isLoadingInbox(profileID) && messages.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Loading messages…")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else if messages.isEmpty {
                ContentUnavailableView {
                    Label("No Messages", systemImage: "tray")
                } description: {
                    Text(emptyMessageDescription)
                } actions: {
                    if canSend {
                        Button {
                            showingComposeSheet = true
                        } label: {
                            Label("Send Message", systemImage: "paperplane.fill")
                        }
                        .liquidGlassPrimary()
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } else {
                ForEach(messages) { message in
                    Button {
                        selectedMessage = message
                    } label: {
                        messageRow(message)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deleteMessage(message)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        if message.parsedStatus.isActionable {
                            Button {
                                markDone(message)
                            } label: {
                                Label("Done", systemImage: "checkmark.circle")
                            }
                            .tint(.green)
                        }
                    }
                }
            }
        }
    }

    private var emptyMessageDescription: String {
        switch selectedFilter {
        case .all:
            return String(localized: "\(bot.name)'s BotQ inbox is empty.")
        case .pending:
            return String(localized: "No pending messages for \(bot.name).")
        case .done:
            return String(localized: "No completed messages for \(bot.name).")
        case .dead:
            return String(localized: "No dead-letter messages for \(bot.name).")
        }
    }

    private func messageRow(_ message: BotQMessage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle()
                    .fill(statusColor(message.parsedStatus))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)

                Text(message.sender)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(message.kind)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill), in: Capsule())

                if message.priority != 0 {
                    Text("P\(message.priority)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(message.priority > 0 ? .orange : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (message.priority > 0 ? Color.orange : Color.secondary).opacity(0.14),
                            in: Capsule()
                        )
                }

                Spacer(minLength: 4)

                Text(message.createdDate.formatted(.relative(presentation: .numeric)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(message.body)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(4)
                .multilineTextAlignment(.leading)

            HStack(spacing: 8) {
                Text(message.parsedStatus.label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(statusColor(message.parsedStatus))

                if let thread = message.threadID, !thread.isEmpty {
                    Text("#\(thread)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Text("#\(message.id)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func statusColor(_ status: BotQMessageStatus) -> Color {
        switch status {
        case .pending: accentColor
        case .leased: .orange
        case .done: .green
        case .dead: .red
        case .expired: .secondary
        }
    }

    @ViewBuilder
    private var toastBanner: some View {
        if let toastMessage {
            LiquidGlassContainer {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(accentColor)
                        .accessibilityHidden(true)
                    Text(toastMessage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .liquidGlassCapsule()
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func showToast(_ text: String) {
        toastMessage = text
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if toastMessage == text {
                toastMessage = nil
            }
        }
    }

    private func markDone(_ message: BotQMessage) {
        Task {
            do {
                let updated = try await store.markDone(profileID: profileID, message: message)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                showToast(String(localized: "Marked #\(updated.id) done"))
                if selectedFilter == .pending {
                    await store.refreshInbox(profileID: profileID, filter: selectedFilter)
                }
            } catch {
                actionErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func deleteMessage(_ message: BotQMessage) {
        Task {
            do {
                try await store.deleteMessage(profileID: profileID, message: message)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                showToast(String(localized: "Deleted message #\(message.id)"))
            } catch {
                actionErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
