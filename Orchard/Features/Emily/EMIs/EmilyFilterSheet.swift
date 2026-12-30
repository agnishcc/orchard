import SwiftUI

struct EmilyFilterSheet: View {
    @Environment(EmilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store

        NavigationStack {
            Form {
                Picker("Sort By", selection: $store.filter.sort) {
                    ForEach(EmilySort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                Section("Show Only") {
                    Picker("Paid For", selection: $store.filter.beneficiary) {
                        Text("Anyone").tag(EmilyBeneficiary?.none)
                        Text("Me").tag(EmilyBeneficiary?.some(.me))
                        Text("Someone Else").tag(EmilyBeneficiary?.some(.other))
                    }
                    Picker("Account", selection: $store.filter.accountID) {
                        Text("Any").tag(String?.none)
                        ForEach(store.accounts) { account in
                            Text(account.label).tag(String?.some(account.id))
                        }
                    }
                    Picker("Tag", selection: $store.filter.tagID) {
                        Text("Any").tag(String?.none)
                        ForEach(store.tags) { tag in
                            Text(tag.name).tag(String?.some(tag.id))
                        }
                    }
                }
                if store.filter.hasExtraFilters {
                    Button("Clear Filters", role: .destructive) {
                        store.filter.beneficiary = nil
                        store.filter.accountID = nil
                        store.filter.tagID = nil
                    }
                }
            }
            .navigationTitle("Filter and Sort")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .applyNativeSheetChrome()
    }
}
