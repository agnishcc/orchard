import SwiftUI

/// Shows what the server's reminder check would send. It never sends anything.
struct EmilyRemindersView: View {
    @Environment(EmilyStore.self) private var store

    @State private var preview: EmilyReminderPreview?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if store.allows(.remindersRun) {
                list
            } else {
                EmilyMissingScopeView(scope: .remindersRun)
            }
        }
        .navigationTitle("Reminder Preview")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        List {
            if let errorMessage {
                Section {
                    EmilyNotice(message: errorMessage) {
                        Task { await load() }
                    }
                }
            }
            if let preview {
                if !preview.configured {
                    Section {
                        EmilyNotice(message: String(localized: "Reminders aren't set up on your server, so none of these would be sent."))
                    }
                }
                section("Would Be Sent", preview.deliveries.filter { !$0.wasAlreadySent })
                section("Already Sent", preview.deliveries.filter(\.wasAlreadySent))
            }
        }
        .overlay {
            if let preview {
                if preview.deliveries.isEmpty, preview.configured {
                    ContentUnavailableView(
                        "No Reminders",
                        systemImage: "bell.slash",
                        description: Text("Nothing is overdue or due soon.")
                    )
                }
            } else if errorMessage == nil {
                ProgressView()
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .safeAreaInset(edge: .bottom) {
            Text("This is only a preview. Opening it doesn't send anything.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding()
        }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ items: [EmilyReminderPreview.Item]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.emiName)
                            Text("\(item.kindTitle) · \(EmilyDay.label(item.dueDate))")
                                .font(.caption)
                                .foregroundStyle(item.kind == "overdue" ? EmilyColors.overdue : Color.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(EmilyMoney.format(item.amountPaise))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func load() async {
        do {
            preview = try await store.previewReminders()
            errorMessage = nil
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }
}
