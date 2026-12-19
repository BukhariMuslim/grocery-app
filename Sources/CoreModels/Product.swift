import Foundation

/// A product in the catalogue, as the app uses it. The API's shape lives in a DTO, not here.
public struct Product: Hashable, Sendable, Identifiable {
    public let id: ProductID
    public let name: String
    public let price: Money
    public let wasPrice: Money?
    public let stock: Int
    public let imageURL: URL?

    public init(id: ProductID, name: String, price: Money, wasPrice: Money? = nil, stock: Int, imageURL: URL? = nil) {
        self.id = id
        self.name = name
        self.price = price
        self.wasPrice = wasPrice
        self.stock = stock
        self.imageURL = imageURL
    }

    public var isInStock: Bool { stock > 0 }
}
