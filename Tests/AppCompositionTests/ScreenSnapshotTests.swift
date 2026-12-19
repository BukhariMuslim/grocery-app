#if canImport(UIKit)
import SwiftUI
import Testing
import SnapshotTesting
import CoreModels
import FakeGroceryAPI
import SearchFeature
import ProductDetailFeature
import CartFeature
import CheckoutFeature
import OrderHistoryFeature
import AppComposition

/// Whole screens, built by the real AppComposer against the fake server, each in a loaded state.
/// They replace UI tests for "does this screen look right": no app launch, a few seconds for all of them.
/// The flows themselves (place an order, reorder, offline) are covered by AcceptanceTests.
///
/// The clock is fixed, so delivery slots and "placed 4 days ago" read the same every day.
/// The first run records missing references and fails; check the images, commit them, run again.
@MainActor
@Suite("Screen snapshots", .snapshots(record: .missing))
struct ScreenSnapshotTests {
    nonisolated private static let now = Date(timeIntervalSince1970: 1_797_336_000)   // 15 Dec 2026, 12:00 UTC, after the newest fixture order

    private func makeComposer() -> AppComposer {
        let server = FakeGroceryServer(latency: .zero, now: { Self.now })
        let composer = AppComposer(httpClient: server, baseURL: FakeGroceryServer.baseURL,
                                   locale: Locale(identifier: "en_IE"), now: { Self.now })
        composer.signIn(.demo)
        return composer
    }

    private func assertScreen<V: View>(_ screen: V, testName: String = #function) {
        let host = UIHostingController(rootView: NavigationStack { screen })
        assertSnapshot(of: host, as: .image(on: .iPhone13), testName: testName)
    }

    private func addToCart(_ ids: [ProductID], with composer: AppComposer) async throws {
        for id in ids {
            let detail = try #require(composer.makeProductDetailModel(id: id))
            await detail.onAppear()
            await detail.addToCart()
        }
    }

    @Test("Shop: every product before the customer types")
    func shop() async {
        let search = makeComposer().makeSearchModel()
        await search.onAppear()
        assertScreen(SearchView(model: search))
    }

    @Test("Product detail")
    func productDetail() async throws {
        let detail = try #require(makeComposer().makeProductDetailModel(id: "eggs"))
        await detail.onAppear()
        assertScreen(ProductDetailView(model: detail))
    }

    @Test("Cart with two products")
    func cart() async throws {
        let composer = makeComposer()
        try await addToCart(["milk", "eggs", "eggs"], with: composer)
        let cart = try #require(composer.cart)
        await cart.onAppear()
        assertScreen(CartView(model: cart, checkout: {}))
    }

    @Test("Checkout with a slot and payment chosen")
    func checkout() async throws {
        let composer = makeComposer()
        try await addToCart(["milk"], with: composer)
        let checkout = try #require(composer.userScope).makeCheckoutModel()
        await checkout.slot.onAppear()
        let slot = try #require(checkout.slot.days.flatMap(\.slots).first { checkout.slot.isBookable($0) })
        checkout.slot.select(slot)
        checkout.payment.select(.payOnDelivery)
        assertScreen(CheckoutView(model: checkout))
    }

    @Test("Order history")
    func orders() async throws {
        let history = try #require(makeComposer().userScope).makeOrderHistoryModel()
        await history.load()
        assertScreen(OrderHistoryView(model: history))
    }
}
#endif
