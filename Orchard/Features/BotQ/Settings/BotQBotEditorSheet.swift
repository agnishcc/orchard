import PhotosUI
import SwiftUI
import UIKit

/// Sets a bot's name and icon, adding the bot if it's new.
struct BotQBotEditorSheet: View {
    private enum IconKind: Hashable {
        case server
        case symbol
        case photo
    }

    @Environment(BotQStore.self) private var store
    @Environment(BotQBotStore.self) private var bots
    @Environment(\.dismiss) private var dismiss

    private let original: BotQBot
    private let isNew: Bool

    @State private var name: String
    @State private var iconKind: IconKind
    @State private var symbolName: String
    @State private var colorHex: String
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var errorMessage: String?

    private let symbolColumns = [GridItem(.adaptive(minimum: 48), spacing: 10)]

    init(bot: BotQBot, isNew: Bool) {
        self.original = bot
        self.isNew = isNew
        _name = State(initialValue: bot.name)
        var kind = IconKind.server
        var symbol = BotQBotIcon.symbolNames[0]
        var color = BotQBotIcon.colorHexes[0]
        switch bot.icon {
        case .server:
            break
        case .symbol(let name, let hex):
            kind = .symbol
            symbol = name
            color = hex
        case .photo:
            kind = .photo
        }
        _iconKind = State(initialValue: kind)
        _symbolName = State(initialValue: symbol)
        _colorHex = State(initialValue: color)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasSavedPhoto: Bool {
        if case .photo = original.icon { return true }
        return false
    }

    private var hasPhoto: Bool {
        photoData != nil || hasSavedPhoto
    }

    private var draft: BotQBot {
        var bot = original
        bot.name = trimmedName
        switch iconKind {
        case .server: bot.icon = .server
        case .symbol: bot.icon = .symbol(name: symbolName, colorHex: colorHex)
        case .photo: bot.icon = hasSavedPhoto ? original.icon : .server
        }
        return bot
    }

    private var unsavedPhoto: UIImage? {
        iconKind == .photo ? photoData.flatMap { UIImage(data: $0) } : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        BotQBotIconView(bot: draft, size: 84, unsavedPhoto: unsavedPhoto)
                        Text("@\(original.id)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section("Name") {
                    TextField("Name", text: $name)
                }

                Section("Icon") {
                    Picker("Icon", selection: $iconKind) {
                        Text("Default").tag(IconKind.server)
                        Text("Symbol").tag(IconKind.symbol)
                        Text("Photo").tag(IconKind.photo)
                    }
                    .pickerStyle(.segmented)

                    switch iconKind {
                    case .server:
                        Text(defaultIconDescription)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    case .symbol:
                        colorRow
                        symbolGrid
                    case .photo:
                        PhotosPicker(selection: $photoItem, matching: .images) { [hasPhoto] in
                            Label(hasPhoto ? "Choose Another Photo" : "Choose Photo", systemImage: "photo")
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
            .navigationTitle(isNew ? "Add Bot" : "Edit Bot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save", action: save)
                        .disabled(trimmedName.isEmpty || (iconKind == .photo && !hasPhoto))
                }
            }
            .task(id: photoItem) {
                await loadPhoto()
            }
        }
        .applyNativeSheetChrome()
    }

    private var defaultIconDescription: String {
        store.profile(for: original.id)?.hasAvatar == true
            ? String(localized: "Uses the bot's picture from the server.")
            : String(localized: "Uses the first letter of the name.")
    }

    private var colorRow: some View {
        LazyVGrid(columns: symbolColumns, spacing: 10) {
            ForEach(Array(BotQBotIcon.colorHexes.enumerated()), id: \.element) { index, hex in
                Button {
                    colorHex = hex
                } label: {
                    Circle()
                        .fill(Color(hexString: hex) ?? .accentColor)
                        .frame(width: 30, height: 30)
                        .overlay {
                            if colorHex == hex {
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Color \(index + 1)")
                .accessibilityAddTraits(colorHex == hex ? .isSelected : [])
            }
        }
    }

    private var symbolGrid: some View {
        LazyVGrid(columns: symbolColumns, spacing: 10) {
            ForEach(BotQBotIcon.symbolNames, id: \.self) { symbol in
                let isSelected = symbolName == symbol
                let color = Color(hexString: colorHex) ?? .accentColor
                Button {
                    symbolName = symbol
                } label: {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(isSelected ? color : Color.primary)
                        .frame(width: 44, height: 44)
                        .background(
                            isSelected ? color.opacity(0.18) : Color(.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    private func loadPhoto() async {
        guard let photoItem else { return }
        errorMessage = nil
        let data = try? await photoItem.loadTransferable(type: Data.self)
        guard !Task.isCancelled else { return }
        guard let data, let icon = BotQBotStore.iconPNG(from: data) else {
            errorMessage = String(localized: "That photo couldn't be loaded.")
            return
        }
        photoData = icon
    }

    private func save() {
        var bot = draft
        do {
            if iconKind == .photo, let photoData {
                bot.icon = try bots.storePhoto(photoData)
            }
            do {
                try bots.save(bot)
            } catch {
                if bot.icon != original.icon {
                    bots.deletePhoto(for: bot.icon)
                }
                throw error
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
