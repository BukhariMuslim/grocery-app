import CoreModels

public struct AuthorizationID: Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

public enum PaymentError: Error, Equatable, Sendable {
    case declined(reason: String)
    /// Safe to retry with the same order ID.
    case timedOut
    /// The provider is down: let the customer pick another method.
    case unavailable
}

// Course examples: the app has no payment step yet (checkout records a `PaymentChoice`), so nothing here has a
// conformer or a caller. They show how checkout would own the payment contract (dependency inversion) and how
// a narrower protocol keeps gift cards from promising refunds (substitution). Wire them in with a payment step.

/// Owned by checkout. The payments side implements it.
public protocol PaymentAuthorizer: Sendable {
    func authorize(_ amount: Money, for orderID: OrderID) async throws(PaymentError) -> AuthorizationID
}

/// What every payment method can do.
public protocol PaymentMethod: Sendable {
    var displayName: String { get }
    func charge(_ amount: Money) async throws
}

/// Only methods that can give money back conform to this.
public protocol RefundablePaymentMethod: PaymentMethod {
    func refund(_ amount: Money) async throws
}
