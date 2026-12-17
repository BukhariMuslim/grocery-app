import Foundation
import Testing
import CoreModels
import FakeGroceryAPI
import CheckoutFeature
@testable import GroceryApp

/// Customer stories, run in-process through the real AppComposer. Only the outer edges are replaced:
/// the network by FakeGroceryServer, disk by in-memory stores. Milliseconds per story, no UI.
@MainActor
@Suite("Acceptance")
struct AcceptanceTests {
    private func makeComposer(server: FakeGroceryServer, cartStore: CartStore = InMemoryCartStore()) -> AppComposer {
        AppComposer(httpClient: server, baseURL: FakeGroceryServer.baseURL, cartStore: cartStore, orderStore: nil,
                    locale: Locale(identifier: "en_IE"))
    }

    @Test("The cart is still there after relaunching with no connection")
    func cartSurvivesOfflineRelaunch() async throws {
        let server = FakeGroceryServer(latency: .zero)
        let store = InMemoryCartStore()

        // First launch, online: add milk from the product screen.
        let firstLaunch = makeComposer(server: server, cartStore: store)
        let milk = firstLaunch.makeProductDetailModel(id: "milk")
        await milk.onAppear()
        await milk.addToCart()

        // Relaunch with no connection, same store.
        server.scenario = .offline
        let secondLaunch = makeComposer(server: server, cartStore: store)
        await secondLaunch.cart.onAppear()
        let search = secondLaunch.makeSearchModel(onSelect: { _ in })
        await search.onAppear()

        #expect(secondLaunch.cart.lineTitles == ["Whole Milk 1L"])
        #expect(search.phase == .failed(message: "You're offline."))
    }

    @Test("Placing an order empties the cart and shows the order first in history")
    func placeOrder() async throws {
        let server = FakeGroceryServer(latency: .zero)
        let composer = makeComposer(server: server)
        let milk = composer.makeProductDetailModel(id: "milk")
        await milk.onAppear()
        await milk.addToCart()

        var placed: [OrderID] = []
        let checkout = composer.makeCheckoutModel(onPlaced: { placed.append($0.id) })
        await checkout.slot.onAppear()
        let slot = try #require(checkout.slot.days.flatMap(\.slots).first { $0.isAvailable })
        checkout.slot.select(slot)
        checkout.payment.select(.payOnDelivery)
        await checkout.placeOrderTapped()

        #expect(placed == ["A-1001"])
        #expect(composer.cart.cart.isEmpty)

        let history = composer.makeOrderHistoryModel()
        await history.load()
        guard case .loaded(let rows) = history.state else { Issue.record("Expected order history"); return }
        #expect(rows.first?.title == "Order A-1001")
    }

    @Test("Reordering adds what's in stock and says what isn't")
    func reorder() async throws {
        let server = FakeGroceryServer(latency: .zero)
        let composer = makeComposer(server: server)
        let history = composer.makeOrderHistoryModel()
        await history.load()

        // A-1000 had eggs, orange juice and yoghurt; orange juice is sold out.
        await history.reorderTapped("A-1000")

        #expect(history.reorderMessage == "Added to your cart. Not available: Orange Juice 1L.")
        #expect(composer.cart.lineTitles == ["Organic free-range large brown eggs, pack of 12", "Greek Yoghurt 500g"])
    }
}
