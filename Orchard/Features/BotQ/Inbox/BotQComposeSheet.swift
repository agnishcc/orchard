import SwiftUI
import UIKit

struct BotQComposeSheet: View {
    private static let presetKinds = ["note", "task", "alert", "spend"]

    @Environment(BotQSettings.self) private var settings
    @Environment(BotQStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let bot: BotQBot
    let onSent: (BotQMessage) -> Void

    @State private var senderText = ""
    @State private var bodyText = ""
    @State private var kind = "note"
    @State private var priority = 0
    @State private var threadText = ""
    @State private var idempotencyKey = UUID().uuidString.lowercased()
    @State private var isSending = false
    @State private var errorMessage: String?

    @FocusState private var isBodyFocused: Bool

    private var bodyByteCount: Int {
        bodyText.utf8.count
    }

    private var canSend: Bool {
        !isSending
            && !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && bodyByteCount <= BotQValidation.maxBodyBytes
            && BotQValidation.isValidName(senderText)
            && BotQValidation.isValidKind(kind)
            && BotQValidation.isValidThread(threadText)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        BotQBotIconView(bot: bot, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("To \(bot.name)")
                                .font(.headline)
                            Text("@\(bot.id)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section {
                    ZStack(alignment: .topLeading) {
                        if bodyText.isEmpty {
                            Text("Write a message for \(bot.name)…")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 4)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $bodyText)
                            .frame(minHeight: 130)
                            .focused($isBodyFocused)
                    }
                } header: {
                    Text("Message")
                } footer: {
                    HStack {
                        if bodyByteCount > BotQValidation.maxBodyBytes {
                            Text("Exceeds maximum size of \(BotQValidation.maxBodyBytes) bytes.")
                                .foregroundStyle(.red)
                        } else {
                            Text("\(bodyByteCount) / \(BotQValidation.maxBodyBytes) bytes")
                        }
                        Spacer()
                    }
                    .monospacedDigit()
                }

                Section("Options") {
                    LabeledContent("From") {
                        TextField(BotQSettings.fallbackSender, text: $senderText)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Picker("Kind", selection: $kind) {
                        ForEach(Self.presetKinds, id: \.self) { item in
                            Text(item).tag(item)
                        }
                    }

                    Stepper(value: $priority, in: -100...100, step: 5) {
                        LabeledContent("Priority", value: "\(priority)")
                    }

                    LabeledContent("Thread") {
                        TextField("optional", text: $threadText)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                if let validationWarning {
                    Section {
                        Text(validationWarning)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("Send") {
                            send()
                        }
                        .fontWeight(.semibold)
                        .disabled(!canSend)
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
            .onAppear {
                if senderText.isEmpty {
                    senderText = settings.effectiveSender
                }
                isBodyFocused = true
            }
        }
        .applyNativeSheetChrome()
    }

    private var validationWarning: String? {
        if !senderText.isEmpty && !BotQValidation.isValidName(senderText) {
            return String(localized: "Sender must start with a lowercase letter or digit and use only lowercase letters, digits, _ or -.")
        }
        if !BotQValidation.isValidThread(threadText) {
            return String(localized: "Thread must not contain spaces.")
        }
        return nil
    }

    private func send() {
        guard canSend else { return }
        isSending = true
        errorMessage = nil
        Task {
            defer { isSending = false }
            do {
                let created = try await store.sendMessage(
                    to: bot.id,
                    from: senderText,
                    body: bodyText,
                    kind: kind,
                    priority: priority,
                    thread: threadText.isEmpty ? nil : threadText,
                    idempotencyKey: idempotencyKey
                )
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onSent(created)
                dismiss()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
