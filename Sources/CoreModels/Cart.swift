import Foundation

/// One product in the cart, with the price it was added at.
public struct CartLine: Hashable, Sendable, Identifiable {
    public let productID: ProductID
    public let name: String
    public let unitPrice: Money
    public internal(set) var quantity: Int

    public init(productID: ProductID, name: String, unitPrice: Money, quantity: Int) {
        self.productID = productID
        self.name = name
        self.unitPrice = unitPrice
        self.quantity = quantity
    }

    public var id: ProductID { productID }
    public var subtotal: Money { unitPrice * quantity }
}

public enum CartError: Error, Equatable, Sendable {
    case quantityLimitReached
    case invalidQuantity
}

/// The cart aggregate. Lines change only through `Cart`'s methods, so its rules always hold.
public struct Cart: Hashable, Sendable {
    public static let maxQuantityPerProduct = 20

    public private(set) var lines: [CartLine]
    public var updatedAt: Date

    public init(lines: [CartLine] = [], updatedAt: Date = .distantPast) {
        self.lines = lines
        self.updatedAt = updatedAt
    }

    public var isEmpty: Bool { lines.isEmpty }
    public var itemCount: Int { lines.reduce(0) { $0 + $1.quantity } }
    public var total: Money { lines.reduce(.zero) { $0 + $1.subtotal } }

    public func quantity(of product: ProductID) -> Int {
        lines.first { $0.productID == product }?.quantity ?? 0
    }

    /// Adds `quantity` of a product. Throws `.quantityLimitReached` past 20 of one product.
    public mutating func add(_ product: Product, quantity: Int = 1) throws(CartError) {
        try add(product.id, name: product.name, price: product.price, quantity: quantity)
    }

    public mutating func add(_ product: ProductID, name: String, price: Money, quantity: Int = 1) throws(CartError) {
        guard quantity > 0 else { throw .invalidQuantity }
        if let index = lines.firstIndex(where: { $0.productID == product }) {
            let newQuantity = lines[index].quantity + quantity
            guard newQuantity <= Self.maxQuantityPerProduct else { throw .quantityLimitReached }
            lines[index].quantity = newQuantity
        } else {
            guard quantity <= Self.maxQuantityPerProduct else { throw .quantityLimitReached }
            lines.append(CartLine(productID: product, name: name, unitPrice: price, quantity: quantity))
        }
    }

    /// Sets a line's quantity; zero removes the line.
    public mutating func setQuantity(_ quantity: Int, of product: ProductID) throws(CartError) {
        guard quantity >= 0 else { throw .invalidQuantity }
        guard quantity <= Self.maxQuantityPerProduct else { throw .quantityLimitReached }
        guard let index = lines.firstIndex(where: { $0.productID == product }) else { return }
        if quantity == 0 {
            lines.remove(at: index)
        } else {
            lines[index].quantity = quantity
        }
    }

    public mutating func remove(_ product: ProductID) {
        lines.removeAll { $0.productID == product }
    }

    public mutating func removeAll() {
        lines.removeAll()
    }
}
