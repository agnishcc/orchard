import SwiftUI

struct EmilyTagsSettingsView: View {
    @Environment(EmilyStore.self) private var store

    @State private var tagToDelete: EmilyTag?
    @State private var actionError: String?

    var body: some View {
        List {
            Section {
                ForEach(store.tags) { tag in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(EmilyColors.tag(tag.color))
                            .frame(width: 12, height: 12)
                            .accessibilityHidden(true)
                        Text(tag.name)
                        Spacer(minLength: 8)
                        Text("\(count(tag))")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("On \(count(tag)) EMIs")
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if store.allows(.tagsWrite) {
                            Button("Delete") { tagToDelete = tag }
                                .tint(.red)
                        }
                    }
                }
            } footer: {
                if !store.tags.isEmpty {
                    Text("Swipe a tag to delete it. Add new ones while adding or editing an EMI.")
                }
            }
        }
        .overlay {
            if !store.allows(.tagsRead) {
                EmilyMissingScopeView(scope: .tagsRead)
            } else if store.tags.isEmpty {
                ContentUnavailableView(
                    "No Tags",
                    systemImage: "tag",
                    description: Text("Add tags while adding or editing an EMI.")
                )
            }
        }
        .refreshable { await store.refresh() }
        .navigationTitle("Tags")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Delete \(tagToDelete?.name ?? "")?",
            isPresented: Binding(get: { tagToDelete != nil }, set: { if !$0 { tagToDelete = nil } }),
            titleVisibility: .visible,
            presenting: tagToDelete
        ) { tag in
            Button("Delete Tag", role: .destructive) { delete(tag) }
            Button("Cancel", role: .cancel) {}
        } message: { tag in
            Text("It's removed from \(count(tag)) EMIs. The EMIs are kept.")
        }
        .emilyErrorAlert($actionError)
    }

    private func count(_ tag: EmilyTag) -> Int {
        store.emis.filter { emi in emi.tags.contains { $0.id == tag.id } }.count
    }

    private func delete(_ tag: EmilyTag) {
        Task {
            do {
                try await store.deleteTag(id: tag.id)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }
}
