import Foundation

/// One page of search results. `nextCursor` is nil on the last page.
public struct SearchPage: Hashable, Sendable {
    public let products: [Product]
    public let nextCursor: String?

    public init(products: [Product], nextCursor: String?) {
        self.products = products
        self.nextCursor = nextCursor
    }

    public static let empty = SearchPage(products: [], nextCursor: nil)
}

/// One page of order history, newest first.
public struct OrderPage: Hashable, Sendable {
    public let orders: [Order]
    public let nextCursor: String?

    public init(orders: [Order], nextCursor: String?) {
        self.orders = orders
        self.nextCursor = nextCursor
    }
}

// The app's ports. Features depend on these; GroceryAPI and Storage conform to them.

public protocol ProductLoader: Sendable {
    func load(_ id: ProductID) async throws(LoadError) -> Product
}

public protocol ProductSearch: Sendable {
    func search(_ query: String, cursor: String?) async throws(LoadError) -> SearchPage
}

public protocol DeliverySlotLoading: Sendable {
    func slots(for postcode: String) async throws(LoadError) -> [DeliverySlot]
}

public protocol OrderHistoryLoading: Sendable {
    func orders(cursor: String?) async throws(LoadError) -> OrderPage
}

/// Adds products to the customer's cart. Product screens depend on this, not on the cart screen.
public protocol CartAdding: Sendable {
    func add(_ product: Product, quantity: Int) async throws
}

/// Loads product images at a given pixel size.
public protocol ImageLoading: Sendable {
    func thumbnail(for url: URL, maxPixelSize: Int) async throws -> Data
}
