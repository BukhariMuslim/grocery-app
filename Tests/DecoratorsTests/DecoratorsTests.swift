import Foundation
import Testing
import CoreModels
import Checkout
import Storage
@testable import Decorators

private let milk = Product(id: "milk", name: "Whole Milk 1L", price: Money(1.19), stock: 10)

@Suite("Caching and fallback")
struct ProductLoaderDecoratorTests {
    @Test("Caches what it loads")
    func caches() async throws {
        let cache = InMemoryProductCache()
        let sut = CachingProductLoader(decoratee: LoaderStub(.success(milk)), cache: cache)
        _ = try await sut.load("milk")
        #expect(await cache.product("milk") == milk)
    }

    @Test("A failed save doesn't fail the load")
    func failedSave() async throws {
        let sut = CachingProductLoader(decoratee: LoaderStub(.success(milk)), cache: FailingCache())
        #expect(try await sut.load("milk") == milk)
    }

    @Test("Falls back to the cached copy when offline")
    func fallsBack() async throws {
        let cache = InMemoryProductCache()
        await cache.save(milk)
        let sut = FallbackProductLoader(primary: LoaderStub(.failure(.offline)), fallback: LocalProductLoader(cache: cache))
        #expect(try await sut.load("milk") == milk)
    }

    @Test("Keeps the network's error when the cache has nothing")
    func keepsPrimaryError() async {
        let sut = FallbackProductLoader(primary: LoaderStub(.failure(.offline)), fallback: LocalProductLoader(cache: InMemoryProductCache()))
        await #expect(throws: LoadError.offline) { try await sut.load("milk") }
    }

    @Test("Doesn't fall back for a cancelled load")
    func noFallbackOnCancel() async {
        let fallback = LoaderSpy()
        let sut = FallbackProductLoader(primary: LoaderStub(.failure(.cancelled)), fallback: fallback)
        await #expect(throws: LoadError.cancelled) { try await sut.load("milk") }
        #expect(fallback.calls == 0)
    }
}

@Suite("Tracked search")
struct TrackedSearchTests {
    @Test("Tracks results and no-results for typed searches only", arguments: [
        ("milk", [milk], ["search_results"]),
        ("unicorn", [], ["search_no_results"]),
        ("", [milk], []),
    ])
    func tracks(query: String, products: [Product], events: [String]) async throws {
        let analytics = AnalyticsSpy()
        let sut = TrackedProductSearch(decoratee: SearchStub(page: SearchPage(products: products, nextCursor: nil)), analytics: analytics)
        _ = try await sut.search(query, cursor: nil)
        #expect(analytics.events == events)
    }

    @Test("Doesn't track loading later pages")
    func noTrackingForPages() async throws {
        let analytics = AnalyticsSpy()
        let sut = TrackedProductSearch(decoratee: SearchStub(page: .empty), analytics: analytics)
        _ = try await sut.search("milk", cursor: "p10")
        #expect(analytics.events.isEmpty)
    }
}

// MARK: - Doubles

private struct LoaderStub: ProductLoader {
    let result: Result<Product, LoadError>
    init(_ result: Result<Product, LoadError>) { self.result = result }
    func load(_ id: ProductID) async throws(LoadError) -> Product { try result.get() }
}

private final class LoaderSpy: ProductLoader, @unchecked Sendable {
    private(set) var calls = 0
    func load(_ id: ProductID) async throws(LoadError) -> Product {
        calls += 1
        throw .notFound
    }
}

private struct FailingCache: ProductCache {
    func save(_ product: Product) async throws { throw CocoaError(.fileWriteNoPermission) }
    func product(_ id: ProductID) async throws -> Product? { nil }
}

private struct SearchStub: ProductSearch {
    let page: SearchPage
    func search(_ query: String, cursor: String?) async throws(LoadError) -> SearchPage { page }
}

private final class AnalyticsSpy: AnalyticsTracking, @unchecked Sendable {
    private(set) var events: [String] = []
    func track(_ event: String) { events.append(event) }
}
