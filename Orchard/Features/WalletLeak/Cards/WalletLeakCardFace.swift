import SwiftUI

/// The front of a card. It shows only what is visible without Face ID.
struct WalletLeakCardFace: View {
    /// Width over height of a bank card.
    static let aspectRatio: CGFloat = 85.6 / 53.98
    /// How much of a card shows above the one in front of it.
    static let stripHeight: CGFloat = 58

    @Environment(WalletLeakDesignStore.self) private var designs

    let bank: String
    let nickname: String
    let network: WalletLeakNetwork
    let lastFour: String
    let style: WalletLeakStyle
    let bankID: String?
    let designID: String?

    private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    private var artwork: WalletLeakArtwork? {
        designs.catalogue?.artwork(bankID: bankID, designID: designID, network: network)
    }

    var body: some View {
        let artwork = artwork
        // Until its picture is ready, a design's card looks like a plain one.
        let design = designs.image(artwork?.design?.background) == nil ? nil : artwork?.design
        let ink: Color = design?.usesDarkInk == true ? .black : .white

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                bankMark(artwork)
                    .layoutPriority(1)
                // A design already carries the card's own name.
                if design.map({ !WalletLeakCatalogue.isSameName(nickname, $0.name) }) ?? true {
                    Text(nickname)
                        .font(.subheadline)
                        .opacity(0.85)
                }
                Spacer(minLength: 0)
                Text("•• \(lastFour)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .fixedSize()
                    .layoutPriority(2)
            }
            .frame(height: 26)
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                if design == nil { chip }
                Spacer(minLength: 0)
                networkMark(artwork)
            }
        }
        .lineLimit(1)
        .foregroundStyle(ink)
        // Keeps the text readable on a busy or bright design.
        .shadow(color: .black.opacity(design != nil && ink == .white ? 0.35 : 0), radius: 2)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            WalletLeakCardBackground(design: artwork?.design, style: style)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
        }
        .contentShape(shape)
        // The card is a fixed size, so its text can only grow so far.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .task(id: artwork) { await designs.load(artwork?.files ?? []) }
    }

    @ViewBuilder
    private func bankMark(_ artwork: WalletLeakArtwork?) -> some View {
        if let logo = designs.image(artwork?.bankLogo) {
            Image(uiImage: logo)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 124, maxHeight: 26, alignment: .leading)
        } else {
            Text(bank)
                .font(.headline)
        }
    }

    private var chip: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(white: 0.92), Color(white: 0.68)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 38, height: 28)
            .opacity(0.85)
    }

    @ViewBuilder
    private func networkMark(_ artwork: WalletLeakArtwork?) -> some View {
        if let logo = designs.image(artwork?.networkLogo) {
            Image(uiImage: logo)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 64, maxHeight: 34, alignment: .bottomTrailing)
        } else {
            networkName
        }
    }

    @ViewBuilder
    private var networkName: some View {
        switch network {
        case .other:
            EmptyView()
        case .visa:
            Text(verbatim: "VISA")
                .font(.title2.weight(.heavy))
                .italic()
        case .amex:
            Text(verbatim: "AMEX")
                .font(.title3.weight(.heavy))
        case .mastercard, .rupay, .diners, .discover, .jcb:
            Text(network.title)
                .font(.title3.weight(.bold))
        }
    }

    private var accessibilityLabel: String {
        let name = [bank, nickname].filter { !$0.isEmpty }.joined(separator: " ")
        let ending = lastFour.map(String.init).joined(separator: " ")
        return network == .other
            ? String(localized: "\(name), ending in \(ending)")
            : String(localized: "\(name), \(network.title) ending in \(ending)")
    }
}

extension WalletLeakCardFace {
    init(card: WalletLeakCard) {
        self.init(
            bank: card.bank,
            nickname: card.nickname,
            network: card.network,
            lastFour: card.lastFour,
            style: card.style,
            bankID: card.bankID,
            designID: card.designID
        )
    }
}
