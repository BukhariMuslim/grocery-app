import Testing
@testable import CoreModels

@Suite("Cart")
struct CartTests {
    private let milk = Product(id: "milk", name: "Whole Milk 1L", price: Money(1.19), stock: 10)
    private let bread = Product(id: "bread", name: "Sourdough Bread", price: Money(3.20), stock: 5)

    @Test("Adding a product twice increases its quantity instead of adding a line")
    func addTwice() throws {
        var cart = Cart()
        try cart.add(milk)
        try cart.add(milk, quantity: 2)
        #expect(cart.lines.count == 1)
        #expect(cart.quantity(of: "milk") == 3)
    }

    @Test("Total is the sum of line subtotals")
    func total() throws {
        var cart = Cart()
        try cart.add(milk, quantity: 2)
        try cart.add(bread)
        #expect(cart.total == Money(5.58))
        #expect(cart.itemCount == 3)
    }

    @Test("Stops at 20 of one product")
    func quantityLimit() throws {
        var cart = Cart()
        try cart.add(milk, quantity: 19)
        try cart.add(milk)
        #expect(throws: CartError.quantityLimitReached) { try cart.add(milk) }
        #expect(cart.quantity(of: "milk") == 20)
    }

    @Test("Setting quantity to zero removes the line")
    func setZero() throws {
        var cart = Cart()
        try cart.add(milk)
        try cart.setQuantity(0, of: "milk")
        #expect(cart.isEmpty)
    }

    @Test("Rejects a zero or negative quantity when adding")
    func invalidQuantity() {
        var cart = Cart()
        #expect(throws: CartError.invalidQuantity) { try cart.add(milk, quantity: 0) }
    }
}
