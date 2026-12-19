import Foundation
import os
import CoreModels
import Checkout

/// Tracks whether searches find anything. The search screen doesn't know analytics exist:
/// the composer wraps its search in this.
public final class TrackedProductSearch: ProductSearch {
    private let decoratee: ProductSearch
    private let analytics: AnalyticsTracking

    public init(decoratee: ProductSearch, analytics: AnalyticsTracking) {
        self.decoratee = decoratee
        self.analytics = analytics
    }

    public func search(_ query: String, cursor: String?) async throws(LoadError) -> SearchPage {
        let page = try await decoratee.search(query, cursor: cursor)
        if cursor == nil, !query.isEmpty {
            analytics.track(page.products.isEmpty ? "search_no_results" : "search_results")
        }
        return page
    }
}

/// An analytics sink that writes events to the unified log. Stands in for a real analytics service.
public struct LoggerAnalytics: AnalyticsTracking {
    private let logger: Logger

    public init(logger: Logger = Logger(subsystem: "com.example.grocery", category: "analytics")) {
        self.logger = logger
    }

    public func track(_ event: String) {
        logger.info("event \(event, privacy: .public)")
    }
}
