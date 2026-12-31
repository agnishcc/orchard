import SwiftUI

/// The cards in an overlapping stack. Opening one lifts it to the top while the
/// others drop off the screen.
struct WalletLeakCardsView: View {
    private struct OpenCard: Equatable {
        let id: UUID
        /// How far below its final place the card was when it was tapped.
        let travel: CGFloat
    }

    private enum ActiveSheet: Identifiable {
        case add
        case edit(WalletLeakContents)
        case reorder

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let contents): contents.id.uuidString
            case .reorder: "reorder"
            }
        }
    }

    private static let margin: CGFloat = 16
    private static let topPadding: CGFloat = 8

    @Environment(WalletLeakStore.self) private var store
    @Environment(WalletLeakDesignStore.self) private var designs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var openCard: OpenCard?
    /// Drives the animation. `openCard` outlives it until the card is back in the stack.
    @State private var isOpen = false
    @State private var sheet: ActiveSheet?
    @State private var errorMessage: String?
    @State private var showingStartFresh = false

    var body: some View {
        NavigationStack {
            content
                .background(Color(.systemGroupedBackground))
                .navigationTitle(MiniApp.walletLeak.title)
                .navigationBarTitleDisplayMode(.inline)
                .appSwitcherToolbar()
                .toolbar { toolbarContent }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add:
                WalletLeakCardFormSheet(newCardStyle: nextStyle, catalogue: designs.catalogue)
            case .edit(let contents):
                WalletLeakCardFormSheet(editing: contents, catalogue: designs.catalogue)
            case .reorder:
                WalletLeakReorderSheet(cards: store.cards)
            }
        }
        .alert(
            "Wallet Leak",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onChange(of: store.isUnlocked) { _, isUnlocked in
            if !isUnlocked { putAwayAtOnce() }
        }
        .onChange(of: store.cards.map(\.id)) { _, ids in
            if let openCard, !ids.contains(openCard.id) { putAwayAtOnce() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let problem = store.storageError {
            List {
                StorageProblemSection(
                    appName: MiniApp.walletLeak.title,
                    error: problem,
                    retry: { store.reload() },
                    startFresh: { try store.startFresh() }
                )
            }
        } else if store.cards.isEmpty {
            ContentUnavailableView {
                Label("No Cards Yet", systemImage: MiniApp.walletLeak.systemImage)
            } description: {
                Text("Card details are encrypted on this iPhone and open only with Face ID.")
            } actions: {
                Button("Add Card") { unlockThen { sheet = .add } }
                    .liquidGlassPrimary()
            }
        } else {
            GeometryReader { viewport in
                let cardHeight = (viewport.size.width - Self.margin * 2) / WalletLeakCardFace.aspectRatio
                ZStack(alignment: .top) {
                    stack(cardHeight: cardHeight, top: viewport.frame(in: .global).minY)
                        // Far enough to clear the tab bar as well.
                        .offset(y: isOpen && !reduceMotion ? viewport.size.height + 200 : 0)
                        .opacity(isOpen && reduceMotion ? 0 : 1)
                        .allowsHitTesting(!isOpen)
                        .accessibilityHidden(isOpen)
                    if let openCard, let card = store.cards.first(where: { $0.id == openCard.id }) {
                        opened(card, travel: openCard.travel, height: cardHeight)
                            .id(card.id)
                    }
                }
            }
        }
    }

    // MARK: - Stack

    private func stack(cardHeight: CGFloat, top: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if store.isKeyMissing { keyMissingNotice }

                VStack(spacing: WalletLeakCardFace.stripHeight - cardHeight) {
                    ForEach(store.cards) { card in
                        GeometryReader { geometry in
                            Button {
                                let y = geometry.frame(in: .global).minY
                                unlockThen { lift(card, from: y - top - Self.topPadding) }
                            } label: {
                                WalletLeakCardFace(card: card)
                                    .shadow(color: .black.opacity(0.25), radius: 5, y: -1)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows the card's details")
                        }
                        .frame(height: cardHeight)
                        .opacity(openCard?.id == card.id ? 0 : 1)
                    }
                }
            }
            .padding(.horizontal, Self.margin)
            .padding(.top, Self.topPadding)
            .padding(.bottom, 24)
        }
    }

    private var keyMissingNotice: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text("These Cards Can't Be Opened")
                    .font(.headline)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Text("Their key is no longer on this iPhone. To get the details back, start fresh, then import a backup in Settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Start Fresh…", role: .destructive) {
                showingStartFresh = true
            }
            .confirmationDialog(
                "Start fresh?",
                isPresented: $showingStartFresh,
                titleVisibility: .visible
            ) {
                Button("Start Fresh", role: .destructive) {
                    perform { try store.startFresh() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This empties the stack. If you have no backup, you will need to add each card again.")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentCard()
    }

    // MARK: - Open card

    private func opened(_ card: WalletLeakCard, travel: CGFloat, height: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                Button(action: putAway) {
                    WalletLeakCardFace(card: card)
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Puts the card back")
                .frame(height: height)
                .offset(y: isOpen ? 0 : travel)
                .zIndex(1)

                details(of: card)
                    .opacity(isOpen ? 1 : 0)
                    .offset(y: isOpen || reduceMotion ? 0 : 60)
            }
            .padding(.horizontal, Self.margin)
            .padding(.top, Self.topPadding)
            .padding(.bottom, 24)
        }
        .onAppear {
            withAnimation(motion) { isOpen = true }
        }
    }

    @ViewBuilder
    private func details(of card: WalletLeakCard) -> some View {
        // Read again on every redraw, so nothing decrypted outlives the lock.
        if store.isUnlocked {
            switch Result(catching: { try store.contents(of: card) }) {
            case .success(let contents):
                WalletLeakDetailsCard(details: contents.details)
            case .failure(let error):
                WalletLeakDamagedCard(message: error.localizedDescription) {
                    perform { try store.delete(id: card.id) }
                }
            }
        }
    }

    private var motion: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.12)
    }

    private func lift(_ card: WalletLeakCard, from travel: CGFloat) {
        openCard = OpenCard(id: card.id, travel: reduceMotion ? 0 : travel)
    }

    private func putAway() {
        withAnimation(motion) {
            isOpen = false
        } completion: {
            // Another card may have been opened in the meantime.
            if !isOpen { openCard = nil }
        }
    }

    private func putAwayAtOnce() {
        isOpen = false
        openCard = nil
    }

    // MARK: - Actions

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let openCard, isOpen {
                Button("Edit") { edit(openCard.id) }
                Button("Done", action: putAway)
                    .fontWeight(.semibold)
            } else if store.storageError == nil {
                if store.cards.count > 1 {
                    Button("Reorder", systemImage: "arrow.up.arrow.down") { sheet = .reorder }
                }
                Button("Add Card", systemImage: "plus") { unlockThen { sheet = .add } }
            }
        }
    }

    /// Starts each new card on a different colour.
    private var nextStyle: WalletLeakStyle {
        WalletLeakStyle.allCases[store.cards.count % WalletLeakStyle.allCases.count]
    }

    private func edit(_ id: UUID) {
        guard let card = store.cards.first(where: { $0.id == id }) else { return }
        unlockThen { sheet = .edit(try store.contents(of: card)) }
    }

    private func unlockThen(_ action: @escaping @MainActor () throws -> Void) {
        Task {
            do {
                try await store.unlock()
                try action()
            } catch WalletLeakError.cancelled {
                // The user chose not to unlock.
            } catch WalletLeakError.keyMissing {
                // The notice above the stack explains this one.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
