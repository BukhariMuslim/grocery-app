import Foundation
import Testing
import CoreModels
import FakeGroceryAPI
import SearchFeature
import ProductDetailFeature
import CartFeature
import CheckoutFeature
import OrderHistoryFeature
import AppComposition

/// Customer stories, run in-process through the real AppComposer. Only the outer edges are replaced:
/// the network by FakeGroceryServer, disk by in-memory stores. Milliseconds per story, no UI.
@MainActor
@Suite("Acceptance")
struct AcceptanceTests {
    private func makeComposer(server: FakeGroceryServer, cartStore: CartStore = InMemoryCartStore(),
                              flags: FeatureFlags = FeatureFlags()) -> AppComposer {
        let composer = AppComposer(httpClient: server, baseURL: FakeGroceryServer.baseURL,
                                   makeCartStore: { _ in cartStore }, flags: flags, locale: Locale(identifier: "en_IE"))
        composer.signIn(.demo)
        return composer
    }

    @Test("The cart is still there after relaunching with no connection")
    func cartSurvivesOfflineRelaunch() async throws {
        let server = FakeGroceryServer(latency: .zero)
        let store = InMemoryCartStore()

        let firstLaunch = makeComposer(server: server, cartStore: store)
        let milk = try #require(firstLaunch.makeProductDetailModel(id: "milk"))
        await milk.onAppear()
        await milk.addToCart()

        server.scenario = .offline
        let secondLaunch = makeComposer(server: server, cartStore: store)
        let cart = try #require(secondLaunch.cart)
        await cart.onAppear()
        let search = secondLaunch.makeSearchModel()
        await search.onAppear()

        #expect(cart.lineTitles == ["Whole Milk 1L"])
        #expect(search.phase == .failed(message: "You're offline."))
    }

    @Test("Placing an order empties the cart, shows the confirmation, and tops the history")
    func placeOrder() async throws {
        let server = FakeGroceryServer(latency: .zero)
        let composer = makeComposer(server: server)
        let milk = try #require(composer.makeProductDetailModel(id: "milk"))
        await milk.onAppear()
        await milk.addToCart()

        let checkout = try #require(composer.userScope).makeCheckoutModel()
        await checkout.slot.onAppear()
        let slot = try #require(checkout.slot.days.flatMap(\.slots).first { checkout.slot.isBookable($0) })
        checkout.slot.select(slot)
        checkout.payment.select(.payOnDelivery)
        await checkout.placeOrderTapped()

        #expect(composer.router.cartPath == [.orderConfirmation("A-1001")])
        #expect(composer.cart?.cart.isEmpty == true)

        let history = try #require(composer.userScope).makeOrderHistoryModel()
        await history.load()
        guard case .loaded(let rows) = history.state else { Issue.record("Expected order history"); return }
        #expect(rows.first?.title == "Order A-1001")
    }

    @Test("Reordering adds what's in stock and says what isn't")
    func reorder() async throws {
        let composer = makeComposer(server: FakeGroceryServer(latency: .zero))
        let history = try #require(composer.userScope).makeOrderHistoryModel()
        await history.load()

        // A-1000 had eggs, orange juice and yoghurt; orange juice is sold out.
        await history.reorderTapped("A-1000")

        #expect(history.reorderMessage == "Added to your cart. Not available: Orange Juice 1L.")
        #expect(composer.cart?.lineTitles == ["Organic free-range large brown eggs, pack of 12", "Greek Yoghurt 500g"])
    }

    @Test("The product screen still works offline for a product seen before")
    func productOfflineFromCache() async throws {
        let server = FakeGroceryServer(latency: .zero)
        let composer = makeComposer(server: server)
        let online = try #require(composer.makeProductDetailModel(id: "eggs"))
        await online.onAppear()

        server.scenario = .offline
        let offline = try #require(composer.makeProductDetailModel(id: "eggs"))
        await offline.onAppear()

        guard case .loaded(let data) = offline.state else { Issue.record("Expected the cached product"); return }
        #expect(data.name == "Organic free-range large brown eggs, pack of 12")
    }

    @Test("Recommendations appear only when the flag is on")
    func recommendationsFlag() async throws {
        for (flags, expected) in [(FeatureFlags(), 3), (FeatureFlags(disabled: [.cartRecommendations]), 0)] {
            let composer = makeComposer(server: FakeGroceryServer(latency: .zero), flags: flags)
            let cart = try #require(composer.cart)
            let milk = try #require(composer.makeProductDetailModel(id: "milk"))
            await milk.onAppear()
            await milk.addToCart()
            await cart.loadRecommendations()
            #expect(cart.recommended.count == expected)
        }
    }
}
