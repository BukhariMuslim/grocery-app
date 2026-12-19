import Foundation

public enum OrderStatus: Hashable, Sendable {
    case placed, picking, outForDelivery, delivered, cancelled
    /// A status this app version doesn't know yet. Kept, so newer servers don't break older apps.
    case unknown(String)
}

/// A placed order.
public struct Order: Hashable, Sendable, Identifiable {
    public let id: OrderID
    public let placedAt: Date
    public let lines: [CartLine]
    public let deliveryFee: Money
    public let discount: Money
    public let status: OrderStatus
    public let slotID: DeliverySlotID?

    public init(id: OrderID, placedAt: Date, lines: [CartLine], deliveryFee: Money = .zero, discount: Money = .zero,
                status: OrderStatus = .placed, slotID: DeliverySlotID? = nil) {
        self.id = id
        self.placedAt = placedAt
        self.lines = lines
        self.deliveryFee = deliveryFee
        self.discount = discount
        self.status = status
        self.slotID = slotID
    }

    public var itemsTotal: Money { lines.reduce(.zero) { $0 + $1.subtotal } }
    public var total: Money { itemsTotal - discount + deliveryFee }
}

/// What order history shows for one order, without its lines.
public struct OrderSummary: Hashable, Sendable, Identifiable {
    public let id: OrderID
    public let placedAt: Date
    public let total: Money
    public let itemCount: Int
    public let status: OrderStatus

    public init(id: OrderID, placedAt: Date, total: Money, itemCount: Int, status: OrderStatus) {
        self.id = id
        self.placedAt = placedAt
        self.total = total
        self.itemCount = itemCount
        self.status = status
    }

    public init(_ order: Order) {
        self.init(id: order.id, placedAt: order.placedAt, total: order.total,
                  itemCount: order.lines.reduce(0) { $0 + $1.quantity }, status: order.status)
    }
}
