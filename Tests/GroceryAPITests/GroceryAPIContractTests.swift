import Foundation
import Testing
import CoreModels
import Checkout
import HTTP
import GroceryAPI
import FakeGroceryAPI

/// The app's real loaders against the fake server: proves both sides agree on the JSON.
@Suite("Grocery API contract")
struct GroceryAPIContractTests {
    private let server = FakeGroceryServer(latency: .zero, now: { Date(timeIntervalSince1970: 1_798_000_000) })
    private var baseURL: URL { FakeGroceryServer.baseURL }

    /// Server time is 05:26 in Amsterdam, so the first open slot is later today.
    private func bookableSlot() async throws -> DeliverySlot {
        let slots = try await RemoteDeliverySlotLoader(client: server, baseURL: baseURL).slots(for: "1011 AB")
        return try #require(slots.first { $0.isAvailable && $0.start > Date(timeIntervalSince1970: 1_798_000_000) })
    }

    @Test("Search returns a page and a cursor, then the last page without one")
    func searchPages() async throws {
        let search = RemoteProductSearch(client: server, baseURL: baseURL)
        let first = try await search.search("", cursor: nil)
        #expect(first.products.count == 10)
        #expect(first.nextCursor != nil)

        var cursor = first.nextCursor
        var all = first.products
        while let next = cursor {
            let page = try await search.search("", cursor: next)
            all += page.products
            cursor = page.nextCursor
        }
        #expect(all.count == 32)
        #expect(Set(all.map(\.id)).count == 32)
    }

    @Test("Search matches every word, ignoring case")
    func searchMatching() async throws {
        let page = try await RemoteProductSearch(client: server, baseURL: baseURL).search("MILK whole", cursor: nil)
        #expect(page.products.map(\.name) == ["Whole Milk 1L"])
    }

    @Test("Loads a product with its offer price and stock")
    func product() async throws {
        let eggs = try await RemoteProductLoader(client: server, baseURL: baseURL).load("eggs")
        #expect(eggs.price == Money(4.49))
        #expect(eggs.wasPrice == Money(5.29))
        #expect(eggs.stock == 2)
    }

    @Test("Availability gives current stock and price, and leaves out products it doesn't know")
    func availability() async throws {
        let stock = try await RemoteAvailability(client: server, baseURL: baseURL).availability(of: ["eggs", "milk", "unicorn"])
        #expect(Set(stock.keys) == ["eggs", "milk"])
        #expect(stock["eggs"]?.stock == 2)
        #expect(stock["eggs"]?.price == Money(4.49))
        #expect(stock["milk"]?.price == Money(1.19))
    }

    @Test("Recommendations are three in-stock offers that aren't in the cart")
    func recommendations() async throws {
        var cart = Cart()
        try cart.add("eggs", name: "Eggs", price: Money(4.49))
        let picks = try await RemoteRecommendations(client: server, baseURL: baseURL).recommendations(for: cart)
        #expect(picks.count == 3)
        #expect(!picks.contains { $0.id == "eggs" })
        #expect(picks.allSatisfy { $0.isInStock && $0.wasPrice != nil })
    }

    @Test("A missing product is notFound")
    func missingProduct() async {
        await #expect(throws: LoadError.notFound) {
            try await RemoteProductLoader(client: server, baseURL: baseURL).load("unicorn")
        }
    }

    @Test("Order history decodes an unknown status instead of failing")
    func unknownStatus() async throws {
        let page = try await RemoteOrderHistory(client: server, baseURL: baseURL).orders(cursor: nil)
        #expect(page.orders.map(\.id) == ["A-1000", "A-0999", "A-0998"])
        #expect(page.orders.first?.status == .unknown("substituted"))
        #expect(page.orders.last?.total == Money(13.52))   // 3 × 1.15 + 3.10 + 2 × 1.49 + 3.99 delivery
    }

    @Test("Delivery slots cover the next 7 days, 4 a day")
    func slots() async throws {
        let slots = try await RemoteDeliverySlotLoader(client: server, baseURL: baseURL).slots(for: "1011 AB")
        #expect(slots.count == 28)
        #expect(slots.contains { !$0.isAvailable })
    }

    @Test("Placing an order reduces stock and appears in history")
    func placeOrder() async throws {
        var cart = Cart()
        try cart.add("eggs", name: "Eggs", price: Money(4.49), quantity: 2)
        let order = try await RemoteOrderPlacer(client: server, baseURL: baseURL).place(NewOrder(cart: cart, slot: try await bookableSlot().id, deliveryOptionID: StandardDelivery().id, discountCode: nil))

        #expect(order.id == "A-1001")
        #expect(order.lines.map(\.quantity) == [2])
        #expect(try await RemoteProductLoader(client: server, baseURL: baseURL).load("eggs").stock == 0)
        #expect(try await RemoteOrderHistory(client: server, baseURL: baseURL).orders(cursor: nil).orders.first?.id == "A-1001")
    }

    @Test("Charges the delivery fee checkout shows", arguments: [
        (1, "standard"),        // €4.49: the slot's fee
        (12, "standard"),       // €53.88: free over €50
        (12, "express"),        // always €9.99
    ])
    func deliveryFee(eggs: Int, delivery: String) async throws {
        server.setStock(20, for: "eggs")
        let slot = try await bookableSlot()
        let option: any DeliveryOption = delivery == "express" ? ExpressDelivery() : StandardDelivery()
        var cart = Cart()
        try cart.add("eggs", name: "Eggs", price: Money(4.49), quantity: eggs)

        let order = try await RemoteOrderPlacer(client: server, baseURL: baseURL).place(NewOrder(cart: cart, slot: slot.id, deliveryOptionID: option.id, discountCode: nil))

        #expect(order.deliveryFee == option.fee(for: order.itemsTotal, slotFee: slot.fee))
    }

    @Test("Charges the discount checkout shows, and the total takes it off")
    func discount() async throws {
        server.setStock(20, for: "eggs")
        var cart = Cart()
        try cart.add("eggs", name: "Eggs", price: Money(4.49), quantity: 5)       // €22.45

        let order = try await RemoteOrderPlacer(client: server, baseURL: baseURL)
            .place(NewOrder(cart: cart, slot: try await bookableSlot().id, deliveryOptionID: StandardDelivery().id, discountCode: "WELCOME10"))

        let welcome10 = DiscountCode.percent(10, expires: .distantFuture, minimumSpend: Money(20))
        let discounted = try DiscountPolicy(now: { Date(timeIntervalSince1970: 1_798_000_000) }).apply(welcome10, to: order.itemsTotal)
        #expect(order.discount == order.itemsTotal - discounted)
        #expect(order.total == order.itemsTotal - order.discount + order.deliveryFee)
    }

    @Test("Refuses a code it doesn't know, or one under its minimum spend", arguments: [("WELCOME10", 1), ("FREEFOOD", 5)])
    func discountRejected(code: String, eggs: Int) async throws {
        server.setStock(20, for: "eggs")
        var cart = Cart()
        try cart.add("eggs", name: "Eggs", price: Money(4.49), quantity: eggs)
        let slot = try await bookableSlot()
        await #expect(throws: OrderRefusal.discountRejected) {
            try await RemoteOrderPlacer(client: server, baseURL: baseURL)
                .place(NewOrder(cart: cart, slot: slot.id, deliveryOptionID: StandardDelivery().id, discountCode: code))
        }
    }

    @Test("Refuses a slot that's full, has started, or is same-day after 14:00")
    func slotRejected() async throws {
        let server = FakeGroceryServer(latency: .zero, now: { Date(timeIntervalSince1970: 1_798_032_600) })   // 14:30 in Amsterdam
        let slots = try await RemoteDeliverySlotLoader(client: server, baseURL: baseURL).slots(for: "1011 AB")
        let full = try #require(slots.first { !$0.isAvailable })
        let started = try #require(slots.first { $0.id.rawValue.hasSuffix("-10") })       // today 10:00
        let tonight = try #require(slots.first { $0.id.rawValue.hasSuffix("-18") })       // today 18:00
        var cart = Cart()
        try cart.add("milk", name: "Milk", price: Money(1.19))
        let placer = RemoteOrderPlacer(client: server, baseURL: baseURL)

        for slot in [full, started, tonight] {
            await #expect(throws: OrderRefusal.slotUnavailable) {
                try await placer.place(NewOrder(cart: cart, slot: slot.id, deliveryOptionID: StandardDelivery().id, discountCode: nil))
            }
        }
        let tomorrow = try #require(slots.first { $0.isAvailable && !Calendar.current.isDate($0.start, inSameDayAs: tonight.start) })
        _ = try await placer.place(NewOrder(cart: cart, slot: tomorrow.id, deliveryOptionID: StandardDelivery().id, discountCode: nil))
    }

    @Test("Sending the same order twice with one key places it once")
    func idempotent() async throws {
        var cart = Cart()
        try cart.add("milk", name: "Milk", price: Money(1.19))
        let placer = RemoteOrderPlacer(client: server, baseURL: baseURL, makeIdempotencyKey: { "same-key" })
        let first = try await placer.place(NewOrder(cart: cart, slot: try await bookableSlot().id, deliveryOptionID: StandardDelivery().id, discountCode: nil))
        let second = try await placer.place(NewOrder(cart: cart, slot: try await bookableSlot().id, deliveryOptionID: StandardDelivery().id, discountCode: nil))
        #expect(first.id == second.id)
    }

    @Test("Ordering more than is in stock fails with the products that ran out")
    func outOfStock() async throws {
        var cart = Cart()
        try cart.add("eggs", name: "Eggs", price: Money(4.49), quantity: 3)
        await #expect(throws: OrderRefusal.outOfStock(["eggs"])) {
            try await RemoteOrderPlacer(client: server, baseURL: baseURL).place(NewOrder(cart: cart, slot: try await bookableSlot().id, deliveryOptionID: StandardDelivery().id, discountCode: nil))
        }
    }

    @Test("Offline maps to .offline, a 503 to .serverUnavailable")
    func failures() async {
        server.scenario = .offline
        await #expect(throws: LoadError.offline) { try await RemoteProductLoader(client: server, baseURL: baseURL).load("milk") }
        server.scenario = .serverError
        await #expect(throws: LoadError.serverUnavailable) { try await RemoteProductLoader(client: server, baseURL: baseURL).load("milk") }
    }

    @Test("A malformed item is dropped and the rest of the page kept")
    func lossyDecoding() async throws {
        let json = #"{"items":[{"id":"milk","name":"Milk","price_minor":119,"currency":"EUR","stock":3},{"id":"broken"}],"next_cursor":null}"#
        let client = StaticResponseClient(status: 200, body: json)
        let page = try await RemoteProductSearch(client: client, baseURL: baseURL).search("milk", cursor: nil)
        #expect(page.products.map(\.id) == ["milk"])
    }

    @Test("Through a real URLSession: the fake server answers via URLProtocol")
    func endToEnd() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        FakeGroceryURLProtocol.install(server, in: configuration)
        let client = URLSessionHTTPClient(session: URLSession(configuration: configuration))
        let milk = try await RemoteProductLoader(client: client, baseURL: baseURL).load("milk")
        #expect(milk.name == "Whole Milk 1L")
    }
}

private struct StaticResponseClient: HTTPClient {
    let status: Int
    let body: String
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
