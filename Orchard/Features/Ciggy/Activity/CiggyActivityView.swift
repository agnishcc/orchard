import SwiftUI

struct CiggyActivityView: View {
    @Environment(CiggyStore.self) private var store

    @State private var sheet: CiggyEntrySheet.Mode?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if let problem = store.storageError {
                    StorageProblemSection(
                        appName: MiniApp.ciggy.title,
                        error: problem,
                        retry: { store.reload() },
                        startFresh: { try store.setAsideDamagedFile() }
                    )
                } else {
                    ForEach(CiggyDaySection.sections(for: store.entries)) { section in
                        Section {
                            ForEach(section.rows) { row in
                                rowView(row)
                            }
                        } header: {
                            header(section)
                        }
                    }
                }
            }
            .overlay {
                if store.storageError == nil && store.entries.isEmpty {
                    ContentUnavailableView(
                        "Nothing Logged",
                        systemImage: MiniApp.ciggy.systemImage,
                        description: Text("Log one on Home, or run the Log Cigarette shortcut.")
                    )
                }
            }
            .navigationTitle("Activity")
            .appSwitcherToolbar()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        sheet = .add
                    } label: {
                        Label("Add Missed Cigarette", systemImage: "plus")
                    }
                    .disabled(store.storageError != nil)
                }
            }
            .sheet(item: $sheet) { mode in
                CiggyEntrySheet(mode: mode, currentPrice: store.pricePaise)
            }
            .alert(
                "Couldn't Delete",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func header(_ section: CiggyDaySection) -> some View {
        HStack {
            Text(section.day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).year()))
            Spacer(minLength: 8)
            Text(
                section.spentPaise > 0
                    ? "\(section.rows.count) · \(CiggyPrice.format(section.spentPaise))"
                    : "\(section.rows.count)"
            )
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func rowView(_ row: CiggyDaySection.Row) -> some View {
        Button {
            sheet = .edit(row.entry)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.entry.smokedAt.formatted(date: .omitted, time: .shortened))
                        .foregroundStyle(Color.primary)
                    if let gap = row.gap {
                        Text("\(ShortDuration.format(gap)) after the last one")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text(row.entry.pricePaise.map(CiggyPrice.format) ?? String(localized: "No price"))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .monospacedDigit()
            .contentShape(Rectangle())
        }
        .accessibilityHint("Edits the time or price")
        .swipeActions {
            Button("Delete", role: .destructive) {
                do {
                    try store.delete(id: row.entry.id)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
