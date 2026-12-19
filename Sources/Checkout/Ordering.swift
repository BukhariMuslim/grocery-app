import Foundation
import CoreModels

/// Everything needed to place an order. A new checkout choice (payment, say) becomes a property here, so
/// `OrderSubmitting.submit(_:)` and `PlaceOrderUseCase.execute(_:)` keep their signatures.
///
/// It can only be made for a non-empty cart with a delivery slot, so every request that exists can be sent.
public struct PlaceOrderRequest: Sendable {
    public let cart: Cart
    public let slot: DeliverySlotID
    public let delivery: any DeliveryOption
    /// The code as the customer entered it; the server applies the discount again.
    public let discountCode: String?

    public init(cart: Cart, slot: DeliverySlotID?, delivery: any DeliveryOption = StandardDelivery(),
                discountCode: String? = nil) throws(CheckoutError) {
        guard !cart.isEmpty else { throw .emptyCart }
        guard let slot else { throw .noDeliverySlot }
        self.cart = cart
        self.slot = slot
        self.delivery = delivery
        self.discountCode = discountCode
    }
}

/// Sends an order to be placed. Owned by checkout; the API module conforms to it.
public protocol OrderSubmitting: Sendable {
    func submit(_ request: PlaceOrderRequest) async throws -> Order
}

public protocol AnalyticsTracking: Sendable {
    func track(_ event: String)
}

/// Used when there's nothing to track to (no consent yet, previews, tests).
public struct NoAnalytics: AnalyticsTracking {
    public init() {}
    public func track(_ event: String) {}
}

public enum CheckoutError: Error, Equatable, Sendable {
    case emptyCart
    case noDeliverySlot
    case outOfStock([ProductID])
    /// The server refused the slot: it filled up, started, or passed the same-day cutoff.
    case slotUnavailable
    /// The server refused the discount code, so the order wasn't placed at the price shown.
    case discountRejected
}

/// Places an order: submits it and records that it happened. `PlaceOrderRequest` has already checked it.
public struct PlaceOrderUseCase: Sendable {
    private let orders: OrderSubmitting
    private let analytics: AnalyticsTracking

    public init(orders: OrderSubmitting, analytics: AnalyticsTracking = NoAnalytics()) {
        self.orders = orders
        self.analytics = analytics
    }

    public func execute(_ request: PlaceOrderRequest) async throws -> Order {
        let order = try await orders.submit(request)
        analytics.track("order_placed")
        return order
    }
}
