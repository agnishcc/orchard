import SwiftUI

/// A card's design, or its colour until the picture is ready.
struct WalletLeakCardBackground: View {
    @Environment(WalletLeakDesignStore.self) private var designs

    let design: WalletLeakCatalogue.Design?
    let style: WalletLeakStyle

    var body: some View {
        Group {
            if let image = designs.image(design?.background) {
                Image(uiImage: image)
                    .resizable()
            } else {
                Rectangle().fill(style.gradient)
            }
        }
        .task(id: design?.background) {
            guard let file = design?.background else { return }
            await designs.load([file])
        }
    }
}

/// A bank as a row in a list: its logo, then its name.
struct WalletLeakBankLabel: View {
    @Environment(WalletLeakDesignStore.self) private var designs
    @Environment(\.colorScheme) private var colorScheme

    let bank: WalletLeakCatalogue.Bank

    private var logo: WalletLeakCatalogue.File {
        colorScheme == .dark ? bank.logoDark : bank.logo
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let image = designs.image(logo) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    Color.clear
                }
            }
            .frame(width: 64, height: 24)
            .accessibilityHidden(true)
            Text(bank.name)
        }
        .task(id: logo) { await designs.load([logo]) }
    }
}

/// The bank's designs side by side, with the plain colour first.
struct WalletLeakDesignPicker: View {
    let designs: [WalletLeakCatalogue.Design]
    let style: WalletLeakStyle
    @Binding var selection: String?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                option(nil, title: String(localized: "Plain Colour"))
                ForEach(designs) { design in
                    option(design, title: design.name)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func option(_ design: WalletLeakCatalogue.Design?, title: String) -> some View {
        let isSelected = design?.id == selection
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Button {
            selection = design?.id
        } label: {
            VStack(spacing: 6) {
                WalletLeakCardBackground(design: design, style: style)
                    .frame(width: 128, height: 128 / WalletLeakCardFace.aspectRatio)
                    .clipShape(shape)
                    .padding(3)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(.tint, lineWidth: 2.5)
                        }
                    }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 128)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
