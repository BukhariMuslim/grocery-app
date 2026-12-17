import Foundation

/// Where the cart is kept between launches. The cart logic doesn't know how.
public protocol CartStore: Sendable {
    func load() async throws -> Cart?
    func save(_ cart: Cart) async throws
    func delete() async throws
}

/// Recent orders kept on the device, for history while offline.
public protocol OrderStore: Sendable {
    func recentOrders(limit: Int) async throws -> [OrderSummary]
    func save(_ orders: [OrderSummary]) async throws
}

/// The catalogue as last downloaded, with when it was saved.
public struct CachedCatalogue: Hashable, Sendable {
    public let products: [Product]
    public let savedAt: Date

    public init(products: [Product], savedAt: Date) {
        self.products = products
        self.savedAt = savedAt
    }
}

public protocol CatalogueStore: Sendable {
    func load() async throws -> CachedCatalogue?
    func save(_ catalogue: CachedCatalogue) async throws
}

/// Keeps the cart in memory. For previews and tests.
public actor InMemoryCartStore: CartStore {
    private var saved: Cart?
    public init(saved: Cart? = nil) { self.saved = saved }
    public func load() -> Cart? { saved }
    public func save(_ cart: Cart) { saved = cart }
    public func delete() { saved = nil }
}
