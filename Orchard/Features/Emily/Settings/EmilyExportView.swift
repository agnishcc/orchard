import SwiftUI

struct EmilyExportView: View {
    private struct ExportedFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    @Environment(EmilyStore.self) private var store

    @State private var includeArchived = true
    @State private var exporting: EmilyExportKind?
    @State private var file: ExportedFile?
    @State private var actionError: String?

    var body: some View {
        Group {
            if store.allows(.exportRead) {
                form
            } else {
                EmilyMissingScopeView(scope: .exportRead)
            }
        }
        .navigationTitle("Export")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var form: some View {
        Form {
            Section {
                Toggle("Include Archived EMIs", isOn: $includeArchived)
            }
            Section {
                ForEach(EmilyExportKind.allCases) { kind in
                    Button {
                        export(kind)
                    } label: {
                        HStack {
                            Label(kind.title, systemImage: "square.and.arrow.up")
                            Spacer()
                            if exporting == kind { ProgressView() }
                        }
                    }
                    .disabled(exporting != nil)
                }
            } footer: {
                Text("Your server makes a CSV file, which opens in any spreadsheet app.")
            }
        }
        .sheet(item: $file, onDismiss: { Self.removeFiles() }) { file in
            EmilyShareSheet(url: file.url)
        }
        .emilyErrorAlert($actionError)
    }

    private static var folder: URL {
        FileManager.default.temporaryDirectory.appending(path: "emily-export", directoryHint: .isDirectory)
    }

    /// The files hold financial details, so they don't stay around after sharing.
    private static func removeFiles() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func export(_ kind: EmilyExportKind) {
        guard exporting == nil else { return }
        exporting = kind
        Task {
            defer { exporting = nil }
            do {
                let data = try await store.exportCSV(kind, includeArchived: includeArchived)
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                let url = Self.folder.appending(path: kind.fileName)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                file = ExportedFile(url: url)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }
}
