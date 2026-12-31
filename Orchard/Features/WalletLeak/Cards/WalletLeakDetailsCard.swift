import SwiftUI

/// An open card's details, each with its own copy button.
struct WalletLeakDetailsCard: View {
    private struct Row: Identifiable {
        let id: String
        let title: String
        let shown: String
        /// What lands on the clipboard. Forms want the number without spaces.
        let copied: String
    }

    let details: WalletLeakDetails

    @State private var copiedRow: String?

    private var rows: [Row] {
        [
            Row(
                id: "number",
                title: String(localized: "Card Number"),
                shown: WalletLeakNumber.grouped(details.number),
                copied: details.number
            ),
            Row(id: "expiry", title: String(localized: "Expiry"), shown: details.expiry, copied: details.expiry),
            Row(id: "cvv", title: String(localized: "CVV"), shown: details.cvv, copied: details.cvv),
            Row(id: "holder", title: String(localized: "Name on Card"), shown: details.holder, copied: details.holder),
        ].filter { !$0.copied.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id {
                        Divider().padding(.leading, 16)
                    }
                    rowView(row)
                }
            }
            .contentCard()

            Text("Copied details leave the clipboard after a minute.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
        }
        .sensoryFeedback(.success, trigger: copiedRow) { _, new in new != nil }
        .task(id: copiedRow) {
            guard copiedRow != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            copiedRow = nil
        }
    }

    private func rowView(_ row: Row) -> some View {
        let isCopied = copiedRow == row.id
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(row.shown)
                    .font(.title3.weight(.medium))
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button {
                WalletLeakClipboard.copy(row.copied)
                copiedRow = row.id
                AccessibilityNotification.Announcement(String(localized: "Copied")).post()
            } label: {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Copy \(row.title)")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
    }
}

/// Shown in place of the details when they can't be decrypted.
struct WalletLeakDamagedCard: View {
    let message: String
    let delete: () -> Void

    @State private var showingConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(message)
                    .font(.subheadline)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Button("Delete Card", role: .destructive) {
                showingConfirmation = true
            }
            .confirmationDialog(
                "Delete this card?",
                isPresented: $showingConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Card", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentCard()
    }
}
