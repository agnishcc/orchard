import SwiftUI
import UIKit

struct EmilyConnectionSheet: View {
    @Environment(EmilySettings.self) private var settings
    @Environment(EmilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var address = ""
    @State private var token = ""
    @State private var isTesting = false
    @State private var errorMessage: String?
    @State private var missingScopes: [EmilyScope] = []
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
                        prompt: Text(verbatim: "https://emily.example.com")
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
                    Text("Emily API")
                } footer: {
                    Text("Create an API token in Emily's web settings. The token is stored in iOS Keychain.")
                }

                if let errorMessage {
                    Section {
                        EmilyNotice(message: errorMessage)
                    }
                }

                Section {
                    Text(Self.names(EmilyScope.allCases.filter { !$0.isOptional }))
                        .font(.footnote.monospaced())
                } header: {
                    Text("Scopes to Give the Token")
                } footer: {
                    Text("Add \(Self.names(EmilyScope.allCases.filter(\.isOptional))) for the activity log, exports and the reminder preview. Orchard never needs tokens:admin.")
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
            .navigationTitle("Emily Connection")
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
                "Disconnect from Emily?",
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
            .alert(
                "Connected, With Limits",
                isPresented: Binding(get: { !missingScopes.isEmpty }, set: { if !$0 { missingScopes = [] } })
            ) {
                Button("OK") { dismiss() }
            } message: {
                Text("This token is missing \(Self.names(missingScopes)). What needs them is hidden or turned off.")
            }
            .onAppear {
                address = settings.serverAddress
            }
        }
        .applyNativeSheetChrome()
    }

    static func names(_ scopes: [EmilyScope]) -> String {
        scopes.map(\.rawValue).joined(separator: ", ")
    }

    private func save() {
        guard canSubmit else { return }
        isTesting = true
        errorMessage = nil
        Task {
            defer { isTesting = false }
            do {
                let missing = try await store.connect(address: address, token: effectiveToken)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                let needed = missing.filter { !$0.isOptional }
                if needed.isEmpty {
                    dismiss()
                } else {
                    missingScopes = needed
                }
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                errorMessage = error.localizedDescription
            }
        }
    }
}
