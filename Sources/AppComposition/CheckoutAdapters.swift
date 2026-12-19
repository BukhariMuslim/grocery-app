import Foundation
import CoreModels
import Checkout
import GroceryAPI

// Checkout owns its ports; the API module doesn't know them. These adapters connect the two here, in the
// composition root, the one module that knows both.

/// Places checkout's order through the API, and turns the server's refusals into `CheckoutError`.
public nonisolated struct RemoteOrderSubmitter: OrderSubmitting {
    let placer: RemoteOrderPlacer

    public init(placer: RemoteOrderPlacer) {
        self.placer = placer
    }

    public func submit(_ request: PlaceOrderRequest) async throws -> Order {
        do {
            return try await placer.place(NewOrder(cart: request.cart, slot: request.slot,
                                                   deliveryOptionID: request.delivery.id, discountCode: request.discountCode))
        } catch let refusal as OrderRefusal {
            throw CheckoutError(refusal)
        }
    }
}

nonisolated extension CheckoutError {
    init(_ refusal: OrderRefusal) {
        switch refusal {
        case .outOfStock(let products): self = .outOfStock(products)
        case .slotUnavailable: self = .slotUnavailable
        case .discountRejected: self = .discountRejected
        }
    }
}

/// Gives reorder the catalogue's current stock and prices.
public nonisolated struct RemoteCatalogueQuery: CatalogueQuerying {
    let availability: RemoteAvailability

    public init(availability: RemoteAvailability) {
        self.availability = availability
    }

    public func availability(of products: [ProductID]) async throws -> [ProductID: (stock: Int, price: Money)] {
        try await availability.availability(of: products)
    }
}
