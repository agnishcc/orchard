import SwiftUI

struct CiggyPriceSheet: View {
    @Environment(CiggyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var price: String
    @State private var errorMessage: String?

    init(currentPrice: Int64?) {
        _price = State(initialValue: CiggyPrice.editable(currentPrice))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EmilyAmountField(title: "Price of One (₹)", text: $price, prompt: String(localized: "None"))
                } footer: {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    } else {
                        Text("Used for cigarettes you log from now on. Earlier ones keep the price they were logged at.")
                    }
                }
            }
            .navigationTitle("Cigarette Price")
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
        .presentationDetents([.medium, .large])
        .applyNativeSheetChrome()
    }

    private func save() {
        do {
            try store.setPrice(CiggyPrice.parse(price))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
