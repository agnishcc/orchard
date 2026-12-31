import SwiftUI

/// Adds a card, or edits an open one.
struct WalletLeakCardFormSheet: View {
    /// How the bank is picked.
    private enum BankChoice: Hashable {
        /// Follows the number.
        case automatic
        /// In the catalogue.
        case known(String)
        /// Typed in.
        case other
    }

    private enum Field: Hashable {
        case bank
        case nickname
        case number
        case expiry
        case cvv
        case holder
    }

    @Environment(WalletLeakStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let id: UUID
    private let isNew: Bool
    private let catalogue: WalletLeakCatalogue?
    /// Kept as saved when there is no catalogue to pick from.
    private let savedBankID: String?

    @State private var bankChoice: BankChoice
    /// Used only when the bank isn't in the catalogue.
    @State private var bank: String
    @State private var nickname: String
    @State private var number: String
    @State private var expiry: String
    @State private var cvv: String
    @State private var holder: String
    @State private var style: WalletLeakStyle
    /// Counts only while its bank is the card's bank.
    @State private var designID: String?
    /// Nil follows the number.
    @State private var chosenNetwork: WalletLeakNetwork?
    @State private var errorMessage: String?
    @State private var showingDeleteConfirmation = false
    @FocusState private var focus: Field?

    init(newCardStyle: WalletLeakStyle, catalogue: WalletLeakCatalogue?) {
        self.init(
            contents: WalletLeakContents(
                id: UUID(),
                bank: "",
                nickname: "",
                network: .other,
                style: newCardStyle,
                details: WalletLeakDetails(number: "", expiry: "", cvv: "", holder: "")
            ),
            isNew: true,
            catalogue: catalogue
        )
    }

    init(editing contents: WalletLeakContents, catalogue: WalletLeakCatalogue?) {
        self.init(contents: contents, isNew: false, catalogue: catalogue)
    }

    private init(contents: WalletLeakContents, isNew: Bool, catalogue: WalletLeakCatalogue?) {
        id = contents.id
        self.isNew = isNew
        self.catalogue = catalogue
        savedBankID = contents.bankID

        // A card saved before there were designs has only the names typed for it.
        let number = contents.details.number
        let match = catalogue?.bank(contents.bankID)
            ?? (contents.bankID == nil ? catalogue?.bank(named: contents.bank, number: number) : nil)
        let choice: BankChoice = if isNew {
            .automatic
        } else if let match {
            match.id == catalogue?.bank(forNumber: number)?.id ? .automatic : .known(match.id)
        } else if catalogue == nil, let savedBankID {
            // The first download may finish while the form is open.
            .known(savedBankID)
        } else {
            .other
        }
        _bankChoice = State(initialValue: choice)
        var designID = contents.designID
        if contents.bankID == nil, let match {
            designID = catalogue?.design(named: contents.nickname, ofBank: match.id)?.id
        }
        _designID = State(initialValue: designID)
        _bank = State(initialValue: contents.bank)
        _nickname = State(initialValue: contents.nickname)
        _number = State(initialValue: WalletLeakNumber.grouped(contents.details.number))
        _expiry = State(initialValue: contents.details.expiry)
        _cvv = State(initialValue: contents.details.cvv)
        _holder = State(initialValue: contents.details.holder)
        _style = State(initialValue: contents.style)
        let detected = WalletLeakNetwork.detect(contents.details.number)
        _chosenNetwork = State(initialValue: contents.network == detected ? nil : contents.network)
    }

    private var digits: String {
        WalletLeakNumber.digits(in: number)
    }

    private var detectedNetwork: WalletLeakNetwork {
        WalletLeakNetwork.detect(digits)
    }

    private var detectedBank: WalletLeakCatalogue.Bank? {
        catalogue?.bank(forNumber: digits)
    }

    /// Nil when the bank has to be typed.
    private var knownBank: WalletLeakCatalogue.Bank? {
        switch bankChoice {
        case .automatic: detectedBank
        case .known(let id): catalogue?.bank(id)
        case .other: nil
        }
    }

    private var bankName: String {
        knownBank?.name ?? bank.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var bankID: String? {
        catalogue == nil ? savedBankID : knownBank?.id
    }

    private var designs: [WalletLeakCatalogue.Design] {
        catalogue?.designs(ofBank: knownBank?.id) ?? []
    }

    private var design: WalletLeakCatalogue.Design? {
        catalogue?.design(designID, ofBank: knownBank?.id)
    }

    private var numberLooksWrong: Bool {
        WalletLeakNumber.isValidLength(digits) && !WalletLeakNumber.passesCheck(digits)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WalletLeakCardFace(
                        bank: bankName.isEmpty ? String(localized: "Bank") : bankName,
                        nickname: nickname,
                        network: chosenNetwork ?? detectedNetwork,
                        lastFour: String(digits.suffix(4)),
                        style: style,
                        bankID: bankID,
                        designID: design?.id
                    )
                    .aspectRatio(WalletLeakCardFace.aspectRatio, contentMode: .fit)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                if let errorMessage {
                    Section {
                        EmilyNotice(message: errorMessage)
                    }
                }

                detailsSection
                nameSection
                if !designs.isEmpty { designSection }
                if design == nil { colourSection }

                if !isNew { deleteSection }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Add Card" : "Edit Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save", action: save)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
        }
        .walletLeakLockable(cancel: { dismiss() })
        // A stray swipe would lose everything typed.
        .interactiveDismissDisabled()
        .applyNativeSheetChrome()
    }

    private var detailsSection: some View {
        Section {
            TextField("Card Number", text: $number)
                .keyboardType(.numberPad)
                .textContentType(.creditCardNumber)
                .monospacedDigit()
                .focused($focus, equals: .number)
                .onChange(of: number) { _, new in
                    let limited = WalletLeakNumber.digits(in: new).prefix(WalletLeakNumber.lengths.upperBound)
                    replace($number, with: WalletLeakNumber.grouped(String(limited)))
                }
            TextField("Expiry (MM/YY)", text: $expiry)
                .keyboardType(.numberPad)
                .textContentType(.creditCardExpiration)
                .monospacedDigit()
                .focused($focus, equals: .expiry)
                .onChange(of: expiry) { _, new in
                    replace($expiry, with: WalletLeakExpiry.format(new))
                }
            TextField("CVV", text: $cvv)
                .keyboardType(.numberPad)
                .textContentType(.creditCardSecurityCode)
                .monospacedDigit()
                .focused($focus, equals: .cvv)
                .onChange(of: cvv) { _, new in
                    replace($cvv, with: String(WalletLeakNumber.digits(in: new).prefix(4)))
                }
            TextField("Name on Card", text: $holder)
                .textContentType(.creditCardName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focus, equals: .holder)
        } header: {
            Text("Encrypted Details")
        } footer: {
            if numberLooksWrong {
                Label {
                    Text("This number has a typo or isn't a standard card number. Check it before saving.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            } else {
                Text("Only the number is required.")
            }
        }
    }

    private var nameSection: some View {
        Section {
            if let catalogue { bankPicker(catalogue.banks) }
            if knownBank == nil {
                TextField(catalogue == nil ? "Bank" : "Bank Name", text: $bank)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .bank)
            }
            TextField("Card Name (optional)", text: $nickname)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focus, equals: .nickname)
            Picker("Network", selection: $chosenNetwork) {
                Text("Automatic (\(detectedNetwork.title))").tag(WalletLeakNetwork?.none)
                ForEach(WalletLeakNetwork.allCases) { network in
                    Text(network.title).tag(WalletLeakNetwork?.some(network))
                }
            }
        } header: {
            Text("On the Card")
        } footer: {
            Text("These and the last 4 digits show without Face ID.")
        }
    }

    private func bankPicker(_ banks: [WalletLeakCatalogue.Bank]) -> some View {
        Picker("Bank", selection: $bankChoice) {
            Text("Automatic (\(detectedBank?.name ?? String(localized: "Not Recognised")))")
                .tag(BankChoice.automatic)
            ForEach(banks) { bank in
                WalletLeakBankLabel(bank: bank)
                    .tag(BankChoice.known(bank.id))
            }
            Text("Other")
                .tag(BankChoice.other)
        }
        .pickerStyle(.navigationLink)
    }

    private var designSection: some View {
        Section {
            WalletLeakDesignPicker(
                designs: designs,
                style: style,
                selection: Binding(get: { design?.id }, set: { choose($0) })
            )
            .listRowInsets(EdgeInsets())
        } header: {
            Text("Design")
        }
    }

    /// Names the card after its design, unless the user named it something else.
    private func choose(_ newID: String?) {
        let typed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDesignName = catalogue?.cards.contains { $0.name == typed } ?? false
        designID = newID
        if let design, typed.isEmpty || isDesignName { nickname = design.name }
    }

    private var colourSection: some View {
        Section("Colour") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 12)], spacing: 12) {
                ForEach(WalletLeakStyle.allCases) { option in
                    Button {
                        style = option
                    } label: {
                        Circle()
                            .fill(option.gradient)
                            .frame(width: 40, height: 40)
                            .overlay {
                                if option == style {
                                    Image(systemName: "checkmark")
                                        .font(.headline)
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.title)
                    .accessibilityAddTraits(option == style ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var deleteSection: some View {
        Section {
            Button("Delete Card", role: .destructive) {
                showingDeleteConfirmation = true
            }
            .confirmationDialog(
                "Delete this card?",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Card", role: .destructive) {
                    perform { try store.delete(id: id) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its details are removed from this iPhone.")
            }
        }
    }

    /// Writes back only a real change, or the field would never settle.
    private func replace(_ text: Binding<String>, with formatted: String) {
        if text.wrappedValue != formatted { text.wrappedValue = formatted }
    }

    private func save() {
        focus = nil
        perform {
            try store.save(
                WalletLeakContents(
                    id: id,
                    bank: bankName,
                    nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
                    network: chosenNetwork ?? detectedNetwork,
                    style: style,
                    bankID: bankID,
                    designID: catalogue == nil ? designID : design?.id,
                    details: WalletLeakDetails(
                        number: digits,
                        expiry: expiry,
                        cvv: cvv,
                        holder: holder.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                )
            )
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Covers a sheet once the wallet locks, keeping what was typed underneath.
private struct WalletLeakLockableModifier: ViewModifier {
    @Environment(WalletLeakStore.self) private var store

    let cancel: () -> Void

    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .disabled(!store.isUnlocked)
            .accessibilityHidden(!store.isUnlocked)
            .overlay {
                if !store.isUnlocked { lockScreen }
            }
    }

    private var lockScreen: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            ContentUnavailableView {
                Label("Locked", systemImage: "lock.fill")
            } description: {
                Text(errorMessage ?? String(localized: "What you typed is still here."))
            } actions: {
                Button("Unlock with Face ID", action: unlock)
                    .liquidGlassPrimary()
                Button("Cancel", action: cancel)
            }
        }
    }

    private func unlock() {
        Task {
            do {
                try await store.unlock()
                errorMessage = nil
            } catch WalletLeakError.cancelled {
                // The user chose not to unlock.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private extension View {
    func walletLeakLockable(cancel: @escaping () -> Void) -> some View {
        modifier(WalletLeakLockableModifier(cancel: cancel))
    }
}
