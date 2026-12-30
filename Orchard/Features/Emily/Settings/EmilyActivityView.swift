import SwiftUI

/// The server's activity log: everything, or one EMI's own changes.
struct EmilyActivityView: View {
    @Environment(EmilyStore.self) private var store
    @Environment(\.appAccentColor) private var accentColor

    var emiID: String?

    @State private var feed = EmilyActivityFeed()
    @State private var type: EmilyActivityType?

    private var loader: EmilyActivityFeed.Loader {
        { [store, emiID] type, offset in
            try await store.activity(type: emiID == nil ? type : .emi, entityID: emiID, offset: offset)
        }
    }

    var body: some View {
        Group {
            if store.allows(.auditRead) {
                list
            } else {
                EmilyMissingScopeView(scope: .auditRead)
            }
        }
        .navigationTitle(emiID == nil ? "Activity" : "History")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        List {
            Section {
                ForEach(feed.entries) { entry in
                    row(entry)
                }
                if let message = feed.errorMessage {
                    EmilyNotice(message: message) {
                        Task { await loadNext() }
                    }
                } else if feed.hasMore, !feed.entries.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        // A new identity per page, so it loads again if it's still on screen.
                        .id(feed.entries.count)
                        .task { await feed.loadMore(using: loader) }
                }
            } footer: {
                if emiID != nil {
                    Text("Payments aren't listed here. The server logs them separately; see Activity in Emily's settings.")
                }
            }
        }
        .overlay {
            if feed.entries.isEmpty, feed.errorMessage == nil {
                if feed.isLoading || feed.hasMore {
                    ProgressView()
                } else {
                    ContentUnavailableView("No Activity", systemImage: "clock")
                }
            }
        }
        .refreshable { await feed.reload(type: type, using: loader) }
        .task(id: type) { await feed.reload(type: type, using: loader) }
        .toolbar {
            if emiID == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Show", selection: $type) {
                            Text("Everything").tag(EmilyActivityType?.none)
                            ForEach(EmilyActivityType.allCases) { type in
                                Label(type.title, systemImage: type.systemImage)
                                    .tag(EmilyActivityType?.some(type))
                            }
                        }
                    } label: {
                        Image(systemName: type == nil
                            ? "line.3.horizontal.decrease.circle"
                            : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter")
                    .accessibilityValue(type?.title ?? String(localized: "Everything"))
                }
            }
        }
    }

    private func loadNext() async {
        if feed.entries.isEmpty {
            await feed.reload(type: type, using: loader)
        } else {
            await feed.loadMore(using: loader)
        }
    }

    private func row(_ entry: EmilyActivity) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: entry.type?.systemImage ?? "circle")
                .foregroundStyle(accentColor)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.summary)
                    .font(.subheadline)
                Text("\(time(entry)) · \(entry.actor)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func time(_ entry: EmilyActivity) -> String {
        EmilyDay.instant(entry.createdAt)?.formatted(date: .abbreviated, time: .shortened) ?? entry.createdAt
    }
}
