import Foundation
import CoreModels

/// One line of a past order: what was bought, and how many.
public struct PastOrderLine: Hashable, Sendable {
    public let productID: ProductID
    public let name: String
    public let quantity: Int

    public init(productID: ProductID, name: String, quantity: Int) {
        self.productID = productID
        self.name = name
        self.quantity = quantity
    }
}

public struct PastOrder: Hashable, Sendable, Identifiable {
    public let id: OrderID
    public let placedAt: Date
    public let lines: [PastOrderLine]

    public init(id: OrderID, placedAt: Date, lines: [PastOrderLine]) {
        self.id = id
        self.placedAt = placedAt
        self.lines = lines
    }
}

/// Today's catalogue facts the reorder needs: stock and current price per product.
public protocol CatalogueQuerying: Sendable {
    func availability(of products: [ProductID]) async throws -> [ProductID: (stock: Int, price: Money)]
}

public struct ReorderResult: Equatable, Sendable {
    public let cart: Cart
    /// Names of items that couldn't be added because they're out of stock.
    public let skipped: [String]
    /// Names of items added at less than the ordered quantity (stock or the per-product limit).
    public let reduced: [String]

    public init(cart: Cart, skipped: [String], reduced: [String]) {
        self.cart = cart
        self.skipped = skipped
        self.reduced = reduced
    }
}

/// "Reorder a past order": adds every in-stock item to the cart at today's prices.
public struct ReorderService: Sendable {
    private let catalogue: CatalogueQuerying

    public init(catalogue: CatalogueQuerying) {
        self.catalogue = catalogue
    }

    public func reorder(_ order: PastOrder, into cart: Cart) async throws -> ReorderResult {
        let availability = try await catalogue.availability(of: order.lines.map(\.productID))
        var cart = cart
        var skipped: [String] = []
        var reduced: [String] = []

        for line in order.lines {
            guard let info = availability[line.productID], info.stock > 0 else {
                skipped.append(line.name)
                continue
            }
            let room = Cart.maxQuantityPerProduct - cart.quantity(of: line.productID)
            let quantity = min(line.quantity, info.stock, room)
            guard quantity > 0 else {
                reduced.append(line.name)
                continue
            }
            if quantity < line.quantity { reduced.append(line.name) }
            try? cart.add(line.productID, name: line.name, price: info.price, quantity: quantity)
        }
        return ReorderResult(cart: cart, skipped: skipped, reduced: reduced)
    }
}
