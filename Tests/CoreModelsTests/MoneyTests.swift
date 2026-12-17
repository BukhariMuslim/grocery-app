import Foundation
import Testing
@testable import CoreModels

@Suite("Money")
struct MoneyTests {
    @Test("Adds exactly, with no floating-point drift")
    func exactAddition() {
        #expect(Money(0.1) + Money(0.2) == Money(0.3))
    }

    @Test("All initialisers agree on the same amount")
    func initialisersAgree() {
        #expect(Money(2.99) == Money(minorUnits: 299, currency: .eur))
        #expect(Money(2.99) == Money(amount: Decimal(string: "2.99")!, currency: .eur))
        #expect(Money(minorUnits: 299, currency: .eur).minorUnits == 299)
    }

    @Test("Zero adds to any currency")
    func zeroIsNeutral() {
        #expect(Money.zero + Money(2.50, .gbp) == Money(2.50, .gbp))
    }

    @Test("Multiplies by a quantity")
    func multiply() {
        #expect(Money(1.19) * 3 == Money(3.57))
    }

    @Test("Formats in its own currency for the given locale")
    func formatting() {
        #expect(Money(2.5, .gbp).formatted(locale: Locale(identifier: "en_GB")) == "£2.50")
        #expect(Money(2.5).formatted(locale: Locale(identifier: "en_IE")) == "€2.50")
    }
}
