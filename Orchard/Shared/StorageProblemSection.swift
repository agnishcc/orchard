import SwiftUI

/// Explains saved data that can't be used, instead of showing it as empty.
struct StorageProblemSection: View {
    let appName: String
    let error: JSONFileError
    let retry: () -> Void
    let startFresh: () throws -> Void

    @State private var showingConfirmation = false
    @State private var failureMessage: String?

    var body: some View {
        Section {
            Label {
                Text(failureMessage ?? description)
                    .font(.subheadline)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Button("Try Again", action: retry)
            if error == .corrupt {
                Button("Start Fresh…", role: .destructive) {
                    showingConfirmation = true
                }
                .confirmationDialog(
                    "Start fresh?",
                    isPresented: $showingConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Start Fresh", role: .destructive) {
                        do {
                            try startFresh()
                        } catch {
                            failureMessage = error.localizedDescription
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The damaged file is kept beside the new one, but \(appName) can't show what was in it.")
                }
            }
        }
    }

    private var description: String {
        error == .corrupt
            ? String(localized: "\(appName)'s saved data is damaged. Nothing has been overwritten.")
            : error.localizedDescription
    }
}
