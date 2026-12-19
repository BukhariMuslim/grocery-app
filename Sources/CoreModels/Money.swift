import Foundation

/// A currency, identified by its ISO 4217 code.
public struct Currency: Hashable, Sendable, Codable {
    public let code: String

    public init(code: String) {
        self.code = code
    }

    public static let eur = Currency(code: "EUR")
    public static let gbp = Currency(code: "GBP")
}

/// An amount of money in one currency. A value object: two equal amounts are interchangeable.
///
/// Amounts are kept as `Decimal`, rounded to two decimal places, so 0.1 + 0.2 is exactly 0.3.
public struct Money: Hashable, Sendable, Codable, Comparable {
    public let amount: Decimal
    public let currency: Currency

    public init(amount: Decimal, currency: Currency) {
        self.amount = Money.rounded(amount)
        self.currency = currency
    }

    /// Convenience for literals in examples and tests: `Money(4.99)` is €4.99.
    public init(_ amount: Double, _ currency: Currency = .eur) {
        self.init(amount: Decimal(string: String(amount)) ?? Decimal(amount), currency: currency)
    }

    /// From an integer amount in minor units (cents): `Money(minorUnits: 299, currency: .eur)` is €2.99.
    public init(minorUnits: Int, currency: Currency) {
        self.init(amount: Decimal(minorUnits) / 100, currency: currency)
    }

    /// The amount in minor units (cents), as sent to and from the API.
    public var minorUnits: Int {
        NSDecimalNumber(decimal: amount * 100).intValue
    }

    /// Zero euros. Zero adds to an amount in any currency.
    public static let zero = Money(amount: 0, currency: .eur)

    public static func + (lhs: Money, rhs: Money) -> Money {
        if lhs.amount == 0 { return rhs }
        if rhs.amount == 0 { return lhs }
        precondition(lhs.currency == rhs.currency, "Can't add \(lhs.currency.code) and \(rhs.currency.code)")
        return Money(amount: lhs.amount + rhs.amount, currency: lhs.currency)
    }

    public static func - (lhs: Money, rhs: Money) -> Money {
        lhs + Money(amount: -rhs.amount, currency: rhs.currency)
    }

    public static func * (lhs: Money, rhs: Int) -> Money {
        Money(amount: lhs.amount * Decimal(rhs), currency: lhs.currency)
    }

    public static func < (lhs: Money, rhs: Money) -> Bool {
        precondition(lhs.amount == 0 || rhs.amount == 0 || lhs.currency == rhs.currency, "Can't compare currencies")
        return lhs.amount < rhs.amount
    }

    /// The amount formatted for `locale`, in this money's own currency.
    public func formatted(locale: Locale) -> String {
        amount.formatted(.currency(code: currency.code).locale(locale))
    }

    private static func rounded(_ value: Decimal) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, 2, .bankers)
        return result
    }
}
