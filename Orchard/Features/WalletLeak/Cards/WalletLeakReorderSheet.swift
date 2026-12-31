import SwiftUI

struct WalletLeakReorderSheet: View {
    @Environment(WalletLeakStore.self) private var store
    @Environment(WalletLeakDesignStore.self) private var designs
    @Environment(\.dismiss) private var dismiss

    @State private var cards: [WalletLeakCard]
    @State private var errorMessage: String?

    init(cards: [WalletLeakCard]) {
        _cards = State(initialValue: cards)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(cards) { card in
                        HStack(spacing: 12) {
                            WalletLeakCardBackground(
                                design: designs.catalogue?.design(card.designID, ofBank: card.bankID),
                                style: card.style
                            )
                            .frame(width: 40, height: 25)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(card.bank)
                                if !card.nickname.isEmpty {
                                    Text(card.nickname)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(card.lastFour)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onMove { cards.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    } else {
                        Text("The last card is at the front of the stack.")
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder Cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
        }
        .applyNativeSheetChrome()
    }

    private func save() {
        do {
            try store.reorder(cards.map(\.id))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
