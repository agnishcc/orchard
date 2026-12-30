import SwiftUI
import UniformTypeIdentifiers

struct CiggyBackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CiggyError.notABackup
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct CiggySettingsView: View {
    private struct Notice {
        let title: String
        let message: String
    }

    @Environment(CiggySettings.self) private var settings
    @Environment(CiggyStore.self) private var store

    @State private var showingPriceSheet = false
    @State private var showingImporter = false
    @State private var showingExporter = false
    @State private var backupFile: CiggyBackupFile?
    @State private var notice: Notice?

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Button {
                    showingPriceSheet = true
                } label: {
                    LabeledContent {
                        Text(store.pricePaise.map(CiggyPrice.format) ?? String(localized: "Not set"))
                    } label: {
                        Label("Cigarette Price", systemImage: "indianrupeesign.circle")
                    }
                }
                .disabled(store.storageError != nil)
            } footer: {
                Text("A new price only applies to cigarettes you log after changing it.")
            }

            Section {
                Button {
                    export()
                } label: {
                    Label("Export Backup", systemImage: "square.and.arrow.up")
                }
                .disabled(store.entries.isEmpty)
                .fileExporter(
                    isPresented: $showingExporter,
                    document: backupFile,
                    contentType: .json,
                    defaultFilename: "Ciggy \(Date.now.formatted(.iso8601.year().month().day()))"
                ) { result in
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
                    importBackup(result)
                }
            } header: {
                Text("Data")
            } footer: {
                if let problem = store.storageError {
                    Text(problem.localizedDescription)
                } else {
                    Text("\(CiggyFormat.count(store.entries.count)) stored only on this iPhone. Importing adds what's missing and changes nothing already here.")
                }
            }

            Section("Appearance") {
                Picker(selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                } label: {
                    Label("Theme", systemImage: "paintpalette")
                }
            }
        }
        .navigationTitle(MiniApp.ciggy.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingPriceSheet) {
            CiggyPriceSheet(currentPrice: store.pricePaise)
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

    private func export() {
        do {
            backupFile = CiggyBackupFile(data: try store.exportBackup())
            showingExporter = true
        } catch {
            notice = Notice(title: String(localized: "Couldn't Export"), message: error.localizedDescription)
        }
    }

    private func importBackup(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer {
                if isScoped { url.stopAccessingSecurityScopedResource() }
            }
            let summary = try store.importBackup(Data(contentsOf: url))
            notice = Notice(title: String(localized: "Import Finished"), message: summary.text)
        } catch {
            notice = Notice(title: String(localized: "Couldn't Import"), message: error.localizedDescription)
        }
    }
}
