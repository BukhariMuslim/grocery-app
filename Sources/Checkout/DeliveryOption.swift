import CoreModels

/// How an order is delivered. A new option is a new type; code that uses options never changes.
public protocol DeliveryOption: Sendable {
    /// Sent to the server with the order, so it charges the same fee the customer saw.
    var id: String { get }
    var name: String { get }
    var showsBadge: Bool { get }
    func fee(for itemsTotal: Money, slotFee: Money) -> Money
}

public struct StandardDelivery: DeliveryOption {
    public init() {}
    public let id = "standard"
    public let name = "Standard"
    public let showsBadge = false
    /// The slot's own fee, free when the items come to more than €50.
    public func fee(for itemsTotal: Money, slotFee: Money) -> Money {
        itemsTotal > Money(50) ? .zero : slotFee
    }
}

public struct ExpressDelivery: DeliveryOption {
    public init() {}
    public let id = "express"
    public let name = "Express"
    public let showsBadge = true
    /// €9.99 for any slot and any total.
    public func fee(for itemsTotal: Money, slotFee: Money) -> Money { Money(9.99) }
}
