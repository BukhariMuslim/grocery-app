import CoreModels

/// What an order will cost, worked out with the same rules the server charges by. A pure value, so the checkout
/// screen only formats it and tests can price an order without a view model.
public struct CheckoutPricing: Equatable, Sendable {
    public let items: Money
    /// Zero until a slot is chosen: the fee depends on it.
    public let delivery: Money
    /// Nil when no code is applied, or `DiscountPolicy` refuses it for these items.
    public let discount: Money?

    /// Adds up like `Order.total`, so the total shown is the total the order records.
    public var total: Money { items - (discount ?? .zero) + delivery }

    public init(cart: Cart, slot: DeliverySlot?, delivery option: any DeliveryOption, discount code: DiscountCode?,
                policy: DiscountPolicy) {
        items = cart.total
        delivery = slot.map { option.fee(for: cart.total, slotFee: $0.fee) } ?? .zero
        discount = code.flatMap { try? policy.apply($0, to: cart.total) }.map { cart.total - $0 }
    }
}
