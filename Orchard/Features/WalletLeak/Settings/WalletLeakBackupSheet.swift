import SwiftUI

/// Asks for a backup's password, then makes or opens the backup.
struct WalletLeakBackupSheet: View {
    enum Mode: Identifiable {
        case export
        case restore(Data)

        var id: String {
            switch self {
            case .export: "export"
            case .restore: "restore"
            }
        }
    }

    enum Outcome {
        case exported(Data)
        case restored(WalletLeakImportSummary)
    }

    @Environment(WalletLeakStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let mode: Mode
    let onFinish: (Outcome) -> Void

    @State private var password = ""
    @State private var repeated = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var isExport: Bool {
        if case .export = mode { true } else { false }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Password", text: $password)
                        .textContentType(isExport ? .newPassword : .password)
                    if isExport {
                        SecureField("Repeat Password", text: $repeated)
                            .textContentType(.newPassword)
                    }
                } footer: {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    } else if isExport {
                        Text("Anyone with the file and this password can read every card. If you forget it, the backup can't be opened.")
                    } else {
                        Text("Enter the password you chose when you exported this backup.")
                    }
                }
            }
            .disabled(isWorking)
            .navigationTitle(isExport ? "Export Backup" : "Import Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isWorking)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button(isExport ? "Export" : "Import", action: start)
                            .disabled(password.isEmpty)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
        .presentationDetents([.medium, .large])
        .applyNativeSheetChrome()
    }

    private func start() {
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            do {
                onFinish(try await run())
                dismiss()
            } catch WalletLeakError.cancelled {
                // The user chose not to unlock.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func run() async throws -> Outcome {
        switch mode {
        case .export:
            guard password.count >= WalletLeakBackup.minimumPasswordLength else {
                throw WalletLeakError.passwordTooShort
            }
            guard password == repeated else { throw WalletLeakError.passwordsDiffer }
            return .exported(try await store.exportBackup(password: password))
        case .restore(let data):
            return .restored(try await store.importBackup(data, password: password))
        }
    }
}
