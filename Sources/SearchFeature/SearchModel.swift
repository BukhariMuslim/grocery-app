import Foundation
import Observation
import CoreModels
import DesignSystem

/// Search as you type: debounced, cancels stale searches, pages with a cursor.
@MainActor
@Observable
public final class SearchModel {
    public enum Phase: Equatable {
        case idle, searching, results, empty
        case failed(message: String)
    }

    public struct Actions {
        public var selectProduct: @MainActor (ProductID) -> Void
        public init(selectProduct: @escaping @MainActor (ProductID) -> Void) {
            self.selectProduct = selectProduct
        }
    }

    public private(set) var query = ""
    public private(set) var phase: Phase = .idle
    public private(set) var rows: [ProductRowViewData] = []
    public private(set) var isLoadingNextPage = false
    public private(set) var hasMore = false

    private var nextCursor: String?
    private var searchTask: Task<Void, Never>?
    private let search: ProductSearch
    private let locale: Locale
    private let sleep: @Sendable (Duration) async throws -> Void
    private let actions: Actions

    public init(search: ProductSearch, locale: Locale = .current, actions: Actions,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.search = search
        self.locale = locale
        self.actions = actions
        self.sleep = sleep
    }

    /// Searches for `query` and returns once its results (or error) are shown. Earlier searches are cancelled.
    public func search(_ query: String) async {
        queryChanged(query)
        await searchTask?.value
    }

    /// Shows all products before the customer types anything.
    public func onAppear() async {
        guard phase == .idle else { return }
        await search("")
    }

    public func queryChanged(_ query: String) {
        self.query = query
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            guard let self else { return }
            do {
                if !query.isEmpty { try await sleep(.milliseconds(300)) }
                try Task.checkCancellation()                                 // a newer keystroke replaced this search
                phase = .searching
                let page = try await search.search(query, cursor: nil)
                guard !Task.isCancelled else { return }
                rows = page.products.map { ProductRowViewData($0, locale: locale) }
                nextCursor = page.nextCursor
                hasMore = page.nextCursor != nil
                phase = rows.isEmpty ? .empty : .results
            } catch LoadError.cancelled {
            } catch is CancellationError {
            } catch {
                phase = .failed(message: Self.message(for: LoadError(error)))
            }
        }
    }

    public func retry() {
        queryChanged(query)
    }

    /// Loads the next page when one of the last five rows appears.
    public func rowAppeared(_ id: ProductID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), index >= rows.count - 5 else { return }
        Task { await loadNextPage() }
    }

    public func loadNextPage() async {
        guard hasMore, !isLoadingNextPage, let cursor = nextCursor else { return }
        isLoadingNextPage = true
        defer { isLoadingNextPage = false }
        do {
            let page = try await search.search(query, cursor: cursor)
            rows += page.products.map { ProductRowViewData($0, locale: locale) }
            nextCursor = page.nextCursor
            hasMore = page.nextCursor != nil
        } catch {
            // keep the rows already shown; the next scroll retries this page
        }
    }

    public func didSelect(_ id: ProductID) {
        actions.selectProduct(id)
    }

    static func message(for error: LoadError) -> String {
        switch error {
        case .offline: String(localized: "You're offline.", bundle: .module)
        case .timedOut: String(localized: "This is taking longer than usual.", bundle: .module)
        default: String(localized: "Couldn't load products. Try again in a moment.", bundle: .module)
        }
    }
}
