import CoreModels

/// Products seen this session, for offline fallback on the product screen.
public actor InMemoryProductCache: ProductCache {
    private var products: [ProductID: Product] = [:]

    public init() {}

    public func save(_ product: Product) {
        products[product.id] = product
    }

    public func product(_ id: ProductID) -> Product? {
        products[id]
    }
}
