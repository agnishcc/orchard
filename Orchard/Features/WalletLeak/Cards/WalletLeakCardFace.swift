import SwiftUI

/// The front of a card. It shows only what is visible without Face ID.
struct WalletLeakCardFace: View {
    /// Width over height of a bank card.
    static let aspectRatio: CGFloat = 85.6 / 53.98
    /// How much of a card shows above the one in front of it.
    static let stripHeight: CGFloat = 58

    let bank: String
    let nickname: String
    let network: WalletLeakNetwork
    let lastFour: String
    let style: WalletLeakStyle

    private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(bank)
                    .font(.headline)
                    .layoutPriority(1)
                Text(nickname)
                    .font(.subheadline)
                    .opacity(0.85)
                Spacer(minLength: 0)
                Text("•• \(lastFour)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .fixedSize()
                    .layoutPriority(2)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                chip
                Spacer(minLength: 0)
                networkMark
            }
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(style.gradient, in: shape)
        .overlay {
            shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
        }
        .contentShape(shape)
        // The card is a fixed size, so its text can only grow so far.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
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
    private var networkMark: some View {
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
            style: card.style
        )
    }
}
