import Foundation
import CoreModels

public enum DiscountCode: Hashable, Sendable {
    case percent(Int, expires: Date, minimumSpend: Money)
}

public enum DiscountError: Error, Equatable, Sendable {
    case expired
    case belowMinimumSpend(Money)
}

/// Applies a discount code to a total. Pure apart from the injected clock.
public struct DiscountPolicy: Sendable {
    private let now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date) {
        self.now = now
    }

    public func apply(_ code: DiscountCode, to total: Money) throws(DiscountError) -> Money {
        switch code {
        case let .percent(percent, expires, minimumSpend):
            guard now() < expires else { throw .expired }
            guard !(total < minimumSpend) else { throw .belowMinimumSpend(minimumSpend) }
            let discount = Money(amount: total.amount * Decimal(percent) / 100, currency: total.currency)
            return total - discount
        }
    }
}
