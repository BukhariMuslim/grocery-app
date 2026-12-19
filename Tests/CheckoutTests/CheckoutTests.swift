import Foundation
import Testing
import CoreModels
import Checkout

@Suite("Delivery options")
struct DeliveryOptionTests {
    @Test("Standard delivery costs the slot's fee, free over €50", arguments: [
        (Money(50), Money(4.99)),
        (Money(50.01), Money.zero),
        (Money(10), Money(4.99)),
    ])
    func standard(itemsTotal: Money, expected: Money) {
        #expect(StandardDelivery().fee(for: itemsTotal, slotFee: Money(4.99)) == expected)
    }

    @Test("Express delivery is always €9.99")
    func express() {
        #expect(ExpressDelivery().fee(for: Money(200), slotFee: Money(3.99)) == Money(9.99))
        #expect(ExpressDelivery().fee(for: Money(10), slotFee: Money(3.99)) == Money(9.99))
    }
}

@Suite("Pricing an order at checkout")
struct CheckoutPricingTests {
    private let policy = DiscountPolicy(now: { Date(timeIntervalSince1970: 1_800_000_000) })
    private let slot = DeliverySlot(id: "slot-1", start: .distantFuture, end: .distantFuture, fee: Money(3.99))
    private let welcome = DiscountCode.percent(10, expires: .distantFuture, minimumSpend: Money(20))

    private func cart(_ price: Double) -> Cart {
        var cart = Cart()
        try? cart.add("milk", name: "Milk", price: Money(price))
        return cart
    }

    @Test("Delivery is zero until a slot is chosen")
    func noSlot() {
        let sut = CheckoutPricing(cart: cart(40), slot: nil, delivery: StandardDelivery(), discount: nil, policy: policy)
        #expect(sut.delivery == .zero)
        #expect(sut.total == Money(40))
    }

    @Test("Adds the delivery option's fee for the slot", arguments: [
        (40.0, false, 43.99),
        (60.0, false, 60.0),        // standard is free over €50
        (60.0, true, 69.99),        // express is always €9.99
    ])
    func delivery(items: Double, express: Bool, total: Double) {
        let option: any DeliveryOption = express ? ExpressDelivery() : StandardDelivery()
        let sut = CheckoutPricing(cart: cart(items), slot: slot, delivery: option, discount: nil, policy: policy)
        #expect(sut.total == Money(total))
    }

    @Test("Takes the discount off the items, then adds delivery")
    func discount() {
        let sut = CheckoutPricing(cart: cart(40), slot: slot, delivery: StandardDelivery(), discount: welcome, policy: policy)
        #expect(sut.discount == Money(4))
        #expect(sut.total == Money(39.99))
    }

    @Test("A code the policy refuses takes nothing off")
    func refusedCode() {
        let sut = CheckoutPricing(cart: cart(10), slot: slot, delivery: StandardDelivery(), discount: welcome, policy: policy)
        #expect(sut.discount == nil)
        #expect(sut.total == Money(13.99))
    }
}

@Suite("Placing an order")
struct PlaceOrderTests {
    @Test("Submits the cart and tracks the order")
    func places() async throws {
        let orders = OrderSubmitterSpy()
        let analytics = AnalyticsSpy()
        let sut = PlaceOrderUseCase(orders: orders, analytics: analytics)

        let order = try await sut.execute(PlaceOrderRequest(cart: .sample(), slot: "slot-1"))

        #expect(order.id == "A-1001")
        #expect(orders.submitted.map(\.slot) == ["slot-1"])
        #expect(analytics.events == ["order_placed"])
    }

    @Test("Can't make an order request for an empty cart")
    func emptyCart() {
        #expect(throws: CheckoutError.emptyCart) {
            try PlaceOrderRequest(cart: Cart(), slot: "slot-1")
        }
    }

    @Test("Can't make an order request without a delivery slot")
    func noSlot() {
        #expect(throws: CheckoutError.noDeliverySlot) {
            try PlaceOrderRequest(cart: .sample(), slot: nil)
        }
    }
}

@Suite("Applying a discount code")
struct DiscountPolicyTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Reduces the total by the code's percentage", arguments: [
        (Money(50), 10, Money(45)),
        (Money(80), 25, Money(60)),
    ])
    func validCode(total: Money, percent: Int, expected: Money) throws {
        let sut = DiscountPolicy(now: { [now] in now })
        let code = DiscountCode.percent(percent, expires: now.addingTimeInterval(86_400), minimumSpend: .zero)
        #expect(try sut.apply(code, to: total) == expected)
    }

    @Test("Rejects an expired code")
    func expired() {
        let sut = DiscountPolicy(now: { [now] in now })
        let code = DiscountCode.percent(10, expires: now, minimumSpend: .zero)
        #expect(throws: DiscountError.expired) { try sut.apply(code, to: Money(50)) }
    }

    @Test("Rejects a total under the minimum spend")
    func minimumSpend() {
        let sut = DiscountPolicy(now: { [now] in now })
        let code = DiscountCode.percent(10, expires: now.addingTimeInterval(60), minimumSpend: Money(20))
        #expect(throws: DiscountError.belowMinimumSpend(Money(20))) { try sut.apply(code, to: Money(19.99)) }
    }

    @Test("Known codes are keyed in upper case, as the app and the server look them up")
    func knownCodesAreUpperCase() {
        #expect(!DiscountCode.known.isEmpty)
        #expect(DiscountCode.known.keys.allSatisfy { $0 == $0.uppercased() })
    }
}

@Suite("Reorder a past order")
struct ReorderTests {
    private let pastOrder = PastOrder(id: "A-900", placedAt: .distantPast, lines: [
        PastOrderLine(productID: "milk", name: "Whole Milk 1L", quantity: 3),
        PastOrderLine(productID: "bread", name: "Sourdough Bread", quantity: 1),
    ])

    @Test("Adds every in-stock item at today's prices")
    func allInStock() async throws {
        let sut = ReorderService(catalogue: CatalogueStub([.milk: (10, Money(1.10)), .bread: (5, Money(2.40))]))
        let result = try await sut.reorder(pastOrder, into: Cart())
        #expect(result.cart.lines.map(\.quantity) == [3, 1])
        #expect(result.cart.total == Money(5.70))
        #expect(result.skipped.isEmpty)
    }

    @Test("Skips out-of-stock items and lists them")
    func someOutOfStock() async throws {
        let sut = ReorderService(catalogue: CatalogueStub([.milk: (10, Money(1.10)), .bread: (0, Money(2.40))]))
        let result = try await sut.reorder(pastOrder, into: Cart())
        #expect(result.cart.lines.map(\.productID) == ["milk"])
        #expect(result.skipped == ["Sourdough Bread"])
    }

    @Test("Adds nothing when every item is out of stock")
    func allOutOfStock() async throws {
        let sut = ReorderService(catalogue: CatalogueStub([.milk: (0, Money(1.10)), .bread: (0, Money(2.40))]))
        let result = try await sut.reorder(pastOrder, into: Cart())
        #expect(result.cart.isEmpty)
        #expect(result.skipped == ["Whole Milk 1L", "Sourdough Bread"])
    }

    @Test("Stops at the per-product quantity limit")
    func quantityLimit() async throws {
        var cart = Cart()
        try cart.add("milk", name: "Whole Milk 1L", price: Money(1.10), quantity: 19)
        let sut = ReorderService(catalogue: CatalogueStub([.milk: (10, Money(1.10)), .bread: (5, Money(2.40))]))
        let result = try await sut.reorder(pastOrder, into: cart)
        #expect(result.cart.quantity(of: "milk") == 20)
        #expect(result.reduced == ["Whole Milk 1L"])
    }

    @Test("Leaves the cart unchanged when the catalogue can't be reached")
    func networkFailure() async {
        let sut = ReorderService(catalogue: CatalogueStub(error: URLError(.notConnectedToInternet)))
        await #expect(throws: URLError.self) { try await sut.reorder(pastOrder, into: Cart()) }
    }
}

// MARK: - Test doubles

private extension ProductID {
    static let milk: ProductID = "milk"
    static let bread: ProductID = "bread"
}

private extension Cart {
    static func sample() -> Cart {
        var cart = Cart()
        try? cart.add("milk", name: "Whole Milk 1L", price: Money(1.19), quantity: 2)
        return cart
    }
}

private final class OrderSubmitterSpy: OrderSubmitting, @unchecked Sendable {
    private(set) var submitted: [(cart: Cart, slot: DeliverySlotID)] = []

    func submit(_ request: PlaceOrderRequest) async throws -> Order {
        submitted.append((request.cart, request.slot))
        return Order(id: "A-1001", placedAt: .distantPast, lines: request.cart.lines, slotID: request.slot)
    }
}

private final class AnalyticsSpy: AnalyticsTracking, @unchecked Sendable {
    private(set) var events: [String] = []
    func track(_ event: String) { events.append(event) }
}

private struct CatalogueStub: CatalogueQuerying {
    let availability: [ProductID: (stock: Int, price: Money)]
    let error: Error?

    init(_ availability: [ProductID: (Int, Money)]) {
        self.availability = availability.mapValues { (stock: $0.0, price: $0.1) }
        self.error = nil
    }

    init(error: Error) {
        self.availability = [:]
        self.error = error
    }

    func availability(of products: [ProductID]) async throws -> [ProductID: (stock: Int, price: Money)] {
        if let error { throw error }
        return availability
    }
}
