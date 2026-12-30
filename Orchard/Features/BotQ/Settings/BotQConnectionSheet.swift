import SwiftUI
import UIKit

struct BotQConnectionSheet: View {
    @Environment(BotQSettings.self) private var settings
    @Environment(BotQStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var address = ""
    @State private var token = ""
    @State private var isTesting = false
    @State private var errorMessage: String?
    @State private var showingDisconnectConfirmation = false

    private var effectiveToken: String {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if let parsed = BotQAddress.parse(address),
           parsed.absoluteString == settings.serverAddress {
            return settings.apiToken
        }
        return ""
    }

    private var canSubmit: Bool {
        !isTesting
            && BotQAddress.parse(address) != nil
            && !effectiveToken.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        "Server URL",
                        text: $address,
                        prompt: Text(verbatim: "https://botq.example.com")
                    )
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    SecureField(
                        settings.apiToken.isEmpty ? "API Token" : "API Token (saved — enter to replace)",
                        text: $token
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                } header: {
                    Text("BotQ API")
                } footer: {
                    Text("Enter your BotQ server's address and API token. The token is stored in iOS Keychain.")
                }

                if let errorMessage {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .accessibilityHidden(true)
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if settings.connection != nil {
                    Section {
                        Button("Disconnect", role: .destructive) {
                            showingDisconnectConfirmation = true
                        }
                        .disabled(isTesting)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("BotQ Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isTesting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isTesting {
                        ProgressView()
                    } else {
                        Button("Test & Save") {
                            save()
                        }
                        .fontWeight(.semibold)
                        .disabled(!canSubmit)
                    }
                }
            }
            .interactiveDismissDisabled(isTesting)
            .confirmationDialog(
                "Disconnect from BotQ?",
                isPresented: $showingDisconnectConfirmation,
                titleVisibility: .visible
            ) {
                Button("Disconnect", role: .destructive) {
                    if store.disconnect() {
                        dismiss()
                    } else {
                        errorMessage = String(localized: "Couldn't remove the saved API token from Keychain.")
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the saved server URL and API token from this device.")
            }
            .onAppear {
                address = settings.serverAddress
            }
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        guard canSubmit else { return }
        isTesting = true
        errorMessage = nil
        Task {
            defer { isTesting = false }
            do {
                _ = try await store.verifyAndSaveConnection(
                    address: address,
                    token: effectiveToken
                )
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
