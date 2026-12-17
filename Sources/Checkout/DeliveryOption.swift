import CoreModels

/// How an order is delivered. A new option is a new type; code that uses options never changes.
public protocol DeliveryOption: Sendable {
    var name: String { get }
    var showsBadge: Bool { get }
    func fee(for itemsTotal: Money) -> Money
}

public struct StandardDelivery: DeliveryOption {
    public init() {}
    public let name = "Standard"
    public let showsBadge = false
    /// Free over €50, otherwise €4.99.
    public func fee(for itemsTotal: Money) -> Money {
        itemsTotal > Money(50) ? .zero : Money(4.99)
    }
}

public struct ExpressDelivery: DeliveryOption {
    public init() {}
    public let name = "Express"
    public let showsBadge = true
    public func fee(for itemsTotal: Money) -> Money { Money(9.99) }
}
