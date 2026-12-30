import Foundation
import Observation

/// The activity log, loaded a page at a time as the user scrolls.
@MainActor
@Observable
final class EmilyActivityFeed {
    typealias Loader = @MainActor (_ type: EmilyActivityType?, _ offset: Int) async throws -> EmilyActivityPage

    private(set) var entries: [EmilyActivity] = []
    private(set) var hasMore = true
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    @ObservationIgnored
    private var type: EmilyActivityType?

    @ObservationIgnored
    private var offset = 0

    /// Goes up on every reload, so a page from before it is dropped.
    @ObservationIgnored
    private var generation = 0

    func reload(type: EmilyActivityType?, using loader: Loader) async {
        generation += 1
        if type != self.type { entries = [] }
        self.type = type
        offset = 0
        hasMore = true
        await load(using: loader)
    }

    func loadMore(using loader: Loader) async {
        guard hasMore, !isLoading else { return }
        await load(using: loader)
    }

    private func load(using loader: Loader) async {
        let current = generation
        let start = offset
        isLoading = true
        errorMessage = nil
        do {
            let page = try await loader(type, start)
            guard current == generation else { return }
            let known = start == 0 ? [] : entries
            // New entries push older ones onto the next page, where they show up again.
            let seen = Set(known.map(\.id))
            entries = known + page.items.filter { !seen.contains($0.id) }
            offset = start + page.items.count
            hasMore = !page.items.isEmpty && page.items.count >= page.limit
        } catch {
            guard current == generation else { return }
            // A cancelled load means the screen went away, which isn't worth an error.
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
        isLoading = false
    }
}
