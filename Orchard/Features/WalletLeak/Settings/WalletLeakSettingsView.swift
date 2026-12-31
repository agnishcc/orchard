import SwiftUI
import UniformTypeIdentifiers

struct WalletLeakBackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw WalletLeakError.notABackup
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct WalletLeakSettingsView: View {
    private struct Notice {
        let title: String
        let message: String
    }

    @Environment(WalletLeakSettings.self) private var settings
    @Environment(WalletLeakStore.self) private var store
    @Environment(WalletLeakDesignStore.self) private var designs
    @Environment(EmilySettings.self) private var emily

    @State private var backupSheet: WalletLeakBackupSheet.Mode?
    /// Handled once the sheet has gone, because only one thing can be presented at a time.
    @State private var outcome: WalletLeakBackupSheet.Outcome?
    @State private var backupFile: WalletLeakBackupFile?
    @State private var showingImporter = false
    @State private var showingExporter = false
    @State private var notice: Notice?

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Button {
                    backupSheet = .export
                } label: {
                    Label("Export Backup", systemImage: "square.and.arrow.up")
                }
                .disabled(store.cards.isEmpty)
                .fileExporter(
                    isPresented: $showingExporter,
                    document: backupFile,
                    contentType: .json,
                    defaultFilename: "Wallet Leak \(Date.now.formatted(.iso8601.year().month().day()))"
                ) { result in
                    backupFile = nil
                    if case .failure(let error) = result {
                        notice = Notice(
                            title: String(localized: "Couldn't Export"),
                            message: error.localizedDescription
                        )
                    }
                }

                Button {
                    showingImporter = true
                } label: {
                    Label("Import Backup", systemImage: "square.and.arrow.down")
                }
                .disabled(store.storageError != nil)
                .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json]) { result in
                    readBackup(result)
                }
            } header: {
                Text("Data")
            } footer: {
                if let problem = store.storageError {
                    Text(problem.localizedDescription)
                } else {
                    Text("Cards stay on this iPhone and are left out of iCloud backups. Deleting Orchard or changing iPhones loses them, so keep an exported backup. Its password protects it.")
                }
            }

            Section {
                Button {
                    Task { await designs.refreshNow() }
                } label: {
                    LabeledContent {
                        if designs.isRefreshing { ProgressView() }
                    } label: {
                        Label("Update Designs", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(designs.isRefreshing || emily.connection == nil)
            } header: {
                Text("Card Designs")
            } footer: {
                designsFooter
            }

            Section {
                Picker(selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                } label: {
                    Label("Theme", systemImage: "paintpalette")
                }
            } header: {
                Text("Appearance")
            } footer: {
                Text("Wallet Leak locks a minute after you leave it.")
            }
        }
        .navigationTitle(MiniApp.walletLeak.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $backupSheet, onDismiss: finish) { mode in
            WalletLeakBackupSheet(mode: mode) { outcome = $0 }
        }
        .alert(
            notice?.title ?? "",
            isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice?.message ?? "")
        }
    }

    @ViewBuilder
    private var designsFooter: some View {
        if emily.connection == nil {
            Text("Connect Emily in its settings to download card designs and logos from the same server.")
        } else if let problem = designs.errorMessage ?? designs.storageError?.localizedDescription {
            Text(problem)
        } else if let catalogue = designs.catalogue, let checkedAt = designs.checkedAt {
            Text("\(catalogue.cards.count) designs and \(catalogue.banks.count) banks, last checked \(checkedAt.formatted(.relative(presentation: .named))). Nothing about your cards is sent.")
        } else {
            Text("Downloaded from your Emily server. Nothing about your cards is sent.")
        }
    }

    private func finish() {
        defer { outcome = nil }
        switch outcome {
        case .exported(let data):
            backupFile = WalletLeakBackupFile(data: data)
            showingExporter = true
        case .restored(let summary):
            notice = Notice(title: String(localized: "Import Finished"), message: summary.text)
        case nil:
            break
        }
    }

    private func readBackup(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer {
                if isScoped { url.stopAccessingSecurityScopedResource() }
            }
            let data = try Data(contentsOf: url)
            try WalletLeakBackup.check(data)
            backupSheet = .restore(data)
        } catch {
            notice = Notice(title: String(localized: "Couldn't Import"), message: error.localizedDescription)
        }
    }
}
