import SwiftUI
import UIKit

struct BotQMessageDetailSheet: View {
    @Environment(BotQStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accentColor

    let bot: BotQBot
    let message: BotQMessage
    let onMarkedDone: (BotQMessage) -> Void
    let onDeleted: (Int64) -> Void

    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var showingDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                Section("Message") {
                    Text(message.body)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                }

                Section("Details") {
                    LabeledContent("Message ID", value: "#\(message.id)")
                    LabeledContent("Inbox", value: "@\(message.inbox)")
                    LabeledContent("From", value: message.sender)
                    LabeledContent("Kind", value: message.kind)
                    LabeledContent {
                        Text(message.parsedStatus.label)
                            .fontWeight(.medium)
                            .foregroundStyle(statusColor)
                    } label: {
                        Text("Status")
                    }
                    LabeledContent("Priority", value: "\(message.priority)")
                    if let thread = message.threadID, !thread.isEmpty {
                        LabeledContent("Thread", value: thread)
                    }
                    if let replyTo = message.replyTo {
                        LabeledContent("Reply To", value: "#\(replyTo)")
                    }
                    LabeledContent("Created", value: message.createdDate.formatted(date: .abbreviated, time: .shortened))
                    if let takenDate = message.takenDate {
                        LabeledContent("Completed", value: takenDate.formatted(date: .abbreviated, time: .shortened))
                    }
                    if message.attempts > 0 {
                        LabeledContent("Attempts", value: "\(message.attempts) / \(message.maxAttempts)")
                    }
                    if let lastError = message.lastError, !lastError.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Last Error")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(lastError)
                                .font(.footnote.monospaced())
                                .foregroundStyle(.red)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    if message.parsedStatus.isActionable {
                        Button {
                            performMarkDone()
                        } label: {
                            Label("Mark as Done", systemImage: "checkmark.circle.fill")
                        }
                        .disabled(isWorking)
                    }

                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label("Delete Message", systemImage: "trash")
                    }
                    .disabled(isWorking)
                }
            }
            .navigationTitle("Message #\(message.id)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog(
                "Delete message #\(message.id)?",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Permanently", role: .destructive) {
                    performDelete()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently removes the message from \(bot.name)'s BotQ queue.")
            }
        }
        .applyNativeSheetChrome()
    }

    private var statusColor: Color {
        switch message.parsedStatus {
        case .pending: accentColor
        case .leased: .orange
        case .done: .green
        case .dead: .red
        case .expired: .secondary
        }
    }

    private func performMarkDone() {
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            do {
                let updated = try await store.markDone(profileID: bot.id, message: message)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onMarkedDone(updated)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func performDelete() {
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            do {
                try await store.deleteMessage(profileID: bot.id, message: message)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onDeleted(message.id)
                dismiss()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
