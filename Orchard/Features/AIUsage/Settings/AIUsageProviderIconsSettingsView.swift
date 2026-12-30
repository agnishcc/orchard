import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Lets the user inspect bundled provider icons and set custom images per provider.
struct AIUsageProviderIconsSettingsView: View {
    private struct ProviderItem: Identifiable, Hashable {
        let id: String
        let name: String
    }

    @Environment(AIUsageStore.self) private var store
    @Environment(AIUsageIconStore.self) private var icons

    @State private var editing: ProviderItem?
    @State private var errorMessage: String?

    private var items: [ProviderItem] {
        var result: [ProviderItem] = []
        var seen: Set<String> = []
        for provider in store.providers {
            let key = AIUsageBundledIcon.normalizedID(provider.id)
            if seen.insert(key).inserted {
                result.append(ProviderItem(id: provider.id, name: provider.name))
            }
        }
        for id in icons.customProviderIDs where seen.insert(id).inserted {
            result.append(ProviderItem(id: id, name: id))
        }
        return result
    }

    var body: some View {
        List {
            if let error = icons.storageError {
                StorageProblemSection(
                    appName: MiniApp.aiUsage.title,
                    error: error,
                    retry: { icons.reload() },
                    startFresh: { try icons.setAsideDamagedFile() }
                )
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            if items.isEmpty {
                Section {
                    Text("Connect to your AI Usage server to customize icons for your providers.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(items) { item in
                        let hasCustom = icons.hasCustomIcon(for: item.id)
                        Button {
                            editing = item
                        } label: {
                            HStack(spacing: 12) {
                                AIUsageProviderIconView(providerID: item.id, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .foregroundStyle(.primary)
                                    Text(item.id)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(hasCustom ? "Custom" : "Default")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            if hasCustom {
                                Button("Reset", role: .destructive) {
                                    reset(item.id)
                                }
                            }
                        }
                    }
                } footer: {
                    Text("Tap a provider to choose a custom photo, image file, or SVG.")
                }
            }
        }
        .navigationTitle("Custom Provider Icons")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadIfStale() }
        .sheet(item: $editing) { item in
            AIUsageProviderIconSheet(providerID: item.id, providerName: item.name)
                .aiUsageAccent()
        }
    }

    private func reset(_ providerID: String) {
        do {
            try icons.removeCustomIcon(for: providerID)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AIUsageProviderIconSheet: View {
    private enum Mode: Hashable {
        case standard
        case custom
    }

    @Environment(AIUsageIconStore.self) private var icons
    @Environment(\.dismiss) private var dismiss

    let providerID: String
    let providerName: String

    @State private var mode: Mode = .standard
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var showingFileImporter = false
    @State private var loadTask: Task<Void, Never>?
    @State private var isLoadingImage = false
    @State private var errorMessage: String?

    private var hasSavedCustom: Bool {
        icons.hasCustomIcon(for: providerID)
    }

    private var hasImage: Bool {
        photoData != nil || hasSavedCustom
    }

    private var unsavedImage: UIImage? {
        mode == .custom ? photoData.flatMap(UIImage.init(data:)) : nil
    }

    private var defaultDescription: String {
        AIUsageBundledIcon.hasBundledIcon(for: providerID)
            ? String(localized: "Uses the built-in icon for this provider.")
            : String(localized: "Uses the default symbol because this provider has no built-in icon.")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        AIUsageProviderIconView(
                            providerID: providerID,
                            size: 76,
                            unsavedCustomImage: unsavedImage,
                            useDefaultOnly: mode == .standard
                        )
                        Text(providerName)
                            .font(.headline)
                        Text(providerID)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section("Icon") {
                    Picker("Icon", selection: $mode) {
                        Text("Default").tag(Mode.standard)
                        Text("Custom Image").tag(Mode.custom)
                    }
                    .pickerStyle(.segmented)

                    switch mode {
                    case .standard:
                        Text(defaultDescription)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    case .custom:
                        PhotosPicker(selection: $photoItem, matching: .images) { [hasImage] in
                            Label(
                                hasImage ? "Choose Another Photo" : "Choose Photo",
                                systemImage: "photo"
                            )
                        }
                        Button {
                            showingFileImporter = true
                        } label: {
                            Label("Choose File", systemImage: "folder")
                        }
                        if isLoadingImage {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            Text("Files can be images or SVGs.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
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
            }
            .navigationTitle("Provider Icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(mode == .custom && (!hasImage || isLoadingImage))
                }
            }
            .onAppear {
                mode = hasSavedCustom ? .custom : .standard
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                loadImage(failure: String(localized: "That photo couldn't be loaded.")) {
                    try? await item.loadTransferable(type: Data.self)
                }
            }
            .fileImporter(isPresented: $showingFileImporter, allowedContentTypes: [.image, .svg]) { result in
                let failure = String(localized: "That file couldn't be opened as an image or SVG.")
                switch result {
                case .success(let url):
                    photoItem = nil
                    loadImage(failure: failure) { await Self.readFile(at: url) }
                case .failure:
                    errorMessage = failure
                }
            }
            .onDisappear { loadTask?.cancel() }
        }
        .applyNativeSheetChrome()
    }

    private func loadImage(failure: String, from read: @escaping @MainActor () async -> Data?) {
        loadTask?.cancel()
        errorMessage = nil
        isLoadingImage = true
        loadTask = Task {
            var icon: Data?
            if let data = await read(), !Task.isCancelled {
                icon = await BotQBotStore.icon(from: data)
            }
            guard !Task.isCancelled else { return }
            isLoadingImage = false
            if let icon {
                photoData = icon
            } else {
                errorMessage = failure
            }
        }
    }

    private static func readFile(at url: URL) async -> Data? {
        await Task.detached {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer {
                if isScoped { url.stopAccessingSecurityScopedResource() }
            }
            return try? Data(contentsOf: url)
        }.value
    }

    private func save() {
        do {
            switch mode {
            case .standard:
                try icons.removeCustomIcon(for: providerID)
            case .custom:
                if let photoData {
                    try icons.setCustomIcon(photoData, for: providerID)
                }
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
