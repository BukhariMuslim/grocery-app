import Foundation

/// A delivery window the customer can book.
public struct DeliverySlot: Hashable, Sendable, Identifiable {
    public let id: DeliverySlotID
    public let start: Date
    public let end: Date
    public let fee: Money
    public let isAvailable: Bool

    public init(id: DeliverySlotID, start: Date, end: Date, fee: Money, isAvailable: Bool = true) {
        self.id = id
        self.start = start
        self.end = end
        self.fee = fee
        self.isAvailable = isAvailable
    }
}
