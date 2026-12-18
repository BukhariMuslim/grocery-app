import Foundation
import CoreModels

/// Sends a cart to be placed as an order. Owned by checkout; the API module conforms to it.
public protocol OrderSubmitting: Sendable {
    func submit(_ cart: Cart, slot: DeliverySlotID, delivery: any DeliveryOption) async throws -> Order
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
}

/// Places an order: checks the cart, submits it, and records that it happened.
public struct PlaceOrderUseCase: Sendable {
    private let orders: OrderSubmitting
    private let analytics: AnalyticsTracking

    public init(orders: OrderSubmitting, analytics: AnalyticsTracking = NoAnalytics()) {
        self.orders = orders
        self.analytics = analytics
    }

    public func execute(_ cart: Cart, slot: DeliverySlotID?, delivery: any DeliveryOption) async throws -> Order {
        guard !cart.isEmpty else { throw CheckoutError.emptyCart }
        guard let slot else { throw CheckoutError.noDeliverySlot }
        let order = try await orders.submit(cart, slot: slot, delivery: delivery)
        analytics.track("order_placed")
        return order
    }
}
