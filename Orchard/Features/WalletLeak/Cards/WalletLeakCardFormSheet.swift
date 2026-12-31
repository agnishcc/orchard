import SwiftUI

/// Adds a card, or edits an open one.
struct WalletLeakCardFormSheet: View {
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

    @State private var bank: String
    @State private var nickname: String
    @State private var number: String
    @State private var expiry: String
    @State private var cvv: String
    @State private var holder: String
    @State private var style: WalletLeakStyle
    /// Nil follows the number.
    @State private var chosenNetwork: WalletLeakNetwork?
    @State private var errorMessage: String?
    @State private var showingDeleteConfirmation = false
    @FocusState private var focus: Field?

    init(newCardStyle: WalletLeakStyle) {
        self.init(
            contents: WalletLeakContents(
                id: UUID(),
                bank: "",
                nickname: "",
                network: .other,
                style: newCardStyle,
                details: WalletLeakDetails(number: "", expiry: "", cvv: "", holder: "")
            ),
            isNew: true
        )
    }

    init(editing contents: WalletLeakContents) {
        self.init(contents: contents, isNew: false)
    }

    private init(contents: WalletLeakContents, isNew: Bool) {
        id = contents.id
        self.isNew = isNew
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

    private var numberLooksWrong: Bool {
        WalletLeakNumber.isValidLength(digits) && !WalletLeakNumber.passesCheck(digits)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WalletLeakCardFace(
                        bank: bank.isEmpty ? String(localized: "Bank") : bank,
                        nickname: nickname,
                        network: chosenNetwork ?? detectedNetwork,
                        lastFour: String(digits.suffix(4)),
                        style: style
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
                lookSection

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
            TextField("Bank", text: $bank)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focus, equals: .bank)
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

    private var lookSection: some View {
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
                    bank: bank.trimmingCharacters(in: .whitespacesAndNewlines),
                    nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
                    network: chosenNetwork ?? detectedNetwork,
                    style: style,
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
