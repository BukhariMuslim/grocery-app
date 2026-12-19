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

@Suite("Placing an order")
struct PlaceOrderTests {
    @Test("Submits the cart and tracks the order")
    func places() async throws {
        let orders = OrderSubmitterSpy()
        let analytics = AnalyticsSpy()
        let sut = PlaceOrderUseCase(orders: orders, analytics: analytics)

        let order = try await sut.execute(.sample(), slot: "slot-1", delivery: StandardDelivery(), discountCode: nil)

        #expect(order.id == "A-1001")
        #expect(orders.submitted.map(\.slot) == ["slot-1"])
        #expect(analytics.events == ["order_placed"])
    }

    @Test("Rejects an empty cart without submitting")
    func emptyCart() async {
        let orders = OrderSubmitterSpy()
        await #expect(throws: CheckoutError.emptyCart) {
            try await PlaceOrderUseCase(orders: orders).execute(Cart(), slot: "slot-1", delivery: StandardDelivery(), discountCode: nil)
        }
        #expect(orders.submitted.isEmpty)
    }

    @Test("Rejects a missing delivery slot")
    func noSlot() async {
        await #expect(throws: CheckoutError.noDeliverySlot) {
            try await PlaceOrderUseCase(orders: OrderSubmitterSpy()).execute(.sample(), slot: nil, delivery: StandardDelivery(), discountCode: nil)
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

    func submit(_ cart: Cart, slot: DeliverySlotID, delivery: any DeliveryOption, discountCode: String?) async throws -> Order {
        submitted.append((cart, slot))
        return Order(id: "A-1001", placedAt: .distantPast, lines: cart.lines, slotID: slot)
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
