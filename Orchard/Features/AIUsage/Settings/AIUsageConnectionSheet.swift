import SwiftUI
import UIKit

struct AIUsageConnectionSheet: View {
    @Environment(AIUsageSettings.self) private var settings
    @Environment(AIUsageStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var address = ""
    @State private var token = ""
    @State private var isTesting = false
    @State private var errorMessage: String?
    @State private var showingDisconnectConfirmation = false

    /// The typed token, or the saved one while the address is unchanged.
    private var effectiveToken: String {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        guard let parsed = EmilyAddress.parse(address),
              parsed.absoluteString == settings.serverAddress else { return "" }
        return settings.apiToken
    }

    private var canSubmit: Bool {
        !isTesting && EmilyAddress.parse(address) != nil && !effectiveToken.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        "Server URL",
                        text: $address,
                        prompt: Text(verbatim: "https://ai-usage.example.com")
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
                    Text("AI Usage Server")
                } footer: {
                    Text("Give the token the usage:read scope, and usage:refresh to check on demand. Orchard never needs tokens:admin. The token is stored in iOS Keychain.")
                }

                if let errorMessage {
                    Section {
                        EmilyNotice(message: errorMessage)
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
            .navigationTitle("AI Usage Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isTesting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isTesting {
                        ProgressView()
                    } else {
                        Button("Test & Save", action: save)
                            .fontWeight(.semibold)
                            .disabled(!canSubmit)
                    }
                }
            }
            .interactiveDismissDisabled(isTesting)
            .confirmationDialog(
                "Disconnect from AI Usage?",
                isPresented: $showingDisconnectConfirmation,
                titleVisibility: .visible
            ) {
                Button("Disconnect", role: .destructive) {
                    do {
                        try store.disconnect()
                        dismiss()
                    } catch {
                        errorMessage = error.localizedDescription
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
                try await store.connect(address: address, token: effectiveToken)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                errorMessage = error.localizedDescription
            }
        }
    }
}
