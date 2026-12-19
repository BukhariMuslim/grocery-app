import Foundation
import Testing
import CoreModels
import Checkout
import GroceryAPI
import Decorators
import FakeGroceryAPI
import CheckoutFeature
import AppComposition
import Storage

@MainActor
@Suite("Composition root")
struct CompositionRootTests {
    private func makeComposer(isDebug: Bool = true) -> AppComposer {
        AppComposer(httpClient: FakeGroceryServer(latency: .zero), baseURL: FakeGroceryServer.baseURL, isDebug: isDebug)
    }

    @Test("Debug builds log product loads; release builds don't")
    func loggingOnlyInDebug() {
        #expect(makeComposer(isDebug: true).makeProductLoader() is LoggingProductLoader)
        #expect(!(makeComposer(isDebug: false).makeProductLoader() is LoggingProductLoader))
    }

    @Test("Customer screens need a signed-in customer")
    func needsUser() throws {
        let sut = makeComposer()
        #expect(sut.userScope == nil)       // checkout and order history are built on the scope, so there's none to build
        sut.signIn(.demo)
        _ = try #require(sut.userScope).makeCheckoutModel()
    }

    @Test("Checkout delivers to the saved postcode, or the demo customer's when none is saved")
    func postcodeFromPreferences() throws {
        let preferences = Preferences(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        preferences.deliveryPostcode = "3511 AB"
        let saved = AppComposer(httpClient: FakeGroceryServer(latency: .zero), baseURL: FakeGroceryServer.baseURL,
                                preferences: preferences)
        saved.signIn(.demo)
        #expect(try #require(saved.userScope).deliveryPostcode == "3511 AB")

        let unsaved = makeComposer()
        unsaved.signIn(.demo)
        #expect(try #require(unsaved.userScope).deliveryPostcode == "1011 AB")
    }

    // The iOS simulator gives an app-less test bundle no Keychain, so this runs where saving works (macOS `swift test`).
    @Test("A signed-in customer is still signed in after relaunching, until they sign out",
          .enabled(if: keychainSaves, "This test host can't write to the Keychain"))
    func staysSignedIn() {
        let tokens = KeychainTokenStore(service: "test.\(UUID().uuidString)")    // a fresh Keychain item per run
        defer { tokens.delete(account: User.demo.id.rawValue) }
        func launch() -> AppComposer {
            let app = AppComposer(httpClient: FakeGroceryServer(latency: .zero), baseURL: FakeGroceryServer.baseURL, tokenStore: tokens)
            app.restoreSession()
            return app
        }

        launch().signIn(.demo)
        let relaunched = launch()
        #expect(relaunched.userScope?.user.id == User.demo.id)

        relaunched.signOut()
        #expect(launch().userScope == nil)
    }

    @Test("Signing out releases the customer's cart and resets navigation")
    func signOutReleasesScope() throws {
        let sut = makeComposer()
        sut.signIn(.demo)
        weak var weakCart = sut.cart
        sut.router.show(.checkout)

        sut.signOut()

        #expect(sut.userScope == nil)
        #expect(weakCart == nil, "The cart should be released with the customer's scope.")
        #expect(sut.router.cartPath.isEmpty && sut.router.tab == .shop)
    }

    @Test("The order adapter turns the server's refusals into checkout errors")
    func orderRefusals() async throws {
        let server = FakeGroceryServer(latency: .zero)
        let api = GroceryAPIClient(client: server, baseURL: FakeGroceryServer.baseURL)
        let sut = RemoteOrderSubmitter(placer: RemoteOrderPlacer(api: api))
        let slots = try await RemoteDeliverySlotLoader(api: api).slots(for: "1011 AB")
        let tomorrow = try #require(slots.first { $0.isAvailable && $0.start > Date().addingTimeInterval(86_400) })
        var lots = Cart()
        try lots.add("eggs", name: "Eggs", price: Money(4.49), quantity: 20)       // more than in stock
        var one = Cart()
        try one.add("milk", name: "Milk", price: Money(1.19))

        await #expect(throws: CheckoutError.outOfStock(["eggs"])) {
            try await sut.submit(PlaceOrderRequest(cart: lots, slot: tomorrow.id))
        }
        await #expect(throws: CheckoutError.discountRejected) {
            try await sut.submit(PlaceOrderRequest(cart: one, slot: tomorrow.id, discountCode: "FREEFOOD"))
        }
    }

    @Test("Each checkout gets a new session")
    func checkoutPerFlow() throws {
        let sut = makeComposer()
        sut.signIn(.demo)
        let first = try #require(sut.userScope).makeCheckoutModel()
        let second = try #require(sut.userScope).makeCheckoutModel()
        first.payment.select(.payOnDelivery)
        #expect(second.payment.selected == nil)
    }
}

@MainActor
@Suite("Router")
struct RouterTests {
    @Test("After placing an order, back doesn't return to checkout")
    func orderPlacedResetsStack() {
        let router = Router()
        router.show(.checkout)
        router.orderPlaced("A-1001")
        #expect(router.cartPath == [.orderConfirmation("A-1001")])
        #expect(router.tab == .cart)
    }

    @Test("Continue shopping leaves the confirmation and goes to the shop")
    func continueShopping() {
        let router = Router()
        router.orderPlaced("A-1001")
        router.continueShopping()
        #expect(router.cartPath.isEmpty)
        #expect(router.tab == .shop)
    }

    @Test("A product link replaces whatever was open in the shop")
    func productLink() {
        let router = Router()
        router.show(.product("milk"))
        router.open(URL(string: "grocery://product/eggs")!)
        #expect(router.shopPath == [.product("eggs")])
    }

    @Test("Unknown links are ignored")
    func unknownLink() {
        let router = Router()
        router.show(.product("milk"))
        router.open(URL(string: "grocery://admin")!)
        #expect(router.shopPath == [.product("milk")])
    }
}

@Suite("Deep links")
struct DeepLinkTests {
    @MainActor
    @Test("Links map to routes", arguments: [
        ("grocery://product/42", Route.product("42")),
        ("https://example.com/product/42", Route.product("42")),
        ("grocery://cart", Route.cart),
        ("grocery://orders", Route.orders),
        ("https://example.com/orders/A-1001", Route.orderConfirmation("A-1001")),
    ])
    func mapsURL(url: String, expected: Route) {
        #expect(Route(url: URL(string: url)!) == expected)
    }

    @MainActor
    @Test("Malformed or foreign links map to nothing", arguments: [
        "grocery://admin", "https://example.com/product", "grocery://product/42/extra", "https://elsewhere.com/product/42",
    ])
    func ignores(url: String) {
        #expect(Route(url: URL(string: url)!) == nil)
    }
}

@Suite("Delivery tracking adapter")
struct TrackingAdapterTests {
    @Test("Maps the client's state code for a known order")
    func known() async throws {
        let server = FakeGroceryServer(latency: .zero)
        let sut = LegacyDeliveryTrackingAdapter(client: LegacyTrackingClient(server: server))
        #expect(try await sut.status(of: "A-0998") == .delivered)    // placed weeks ago
    }

    @Test("Resumes with an error when the client calls back with neither value nor error")
    func unknown() async {
        let sut = LegacyDeliveryTrackingAdapter(client: LegacyTrackingClient(server: FakeGroceryServer(latency: .zero)))
        await #expect(throws: TrackingError.unknown) { try await sut.status(of: "A-9999") }
    }
}

@MainActor
@Suite("Product images")
struct ThumbnailLoaderTests {
    private let url = FakeGroceryServer.baseURL.appending(path: "v1/images/milk.png")

    @Test("Two rows asking for the same image at once share one download")
    func sharesDownload() async throws {
        let server = FakeGroceryServer(latency: .milliseconds(100))
        let loader = AppComposer(httpClient: server, baseURL: FakeGroceryServer.baseURL).imageLoader

        async let first = loader.thumbnail(for: url, maxPixelSize: 96)
        async let second = loader.thumbnail(for: url, maxPixelSize: 96)
        let images = try await [first, second]

        #expect(images[0] == images[1])
        #expect(server.requests.count == 1)
    }

    @Test("A failed download isn't kept: the next request tries again")
    func retriesAfterFailure() async throws {
        let server = FakeGroceryServer(scenario: .offline, latency: .zero)
        let loader = AppComposer(httpClient: server, baseURL: FakeGroceryServer.baseURL).imageLoader

        await #expect(throws: URLError.self) { try await loader.thumbnail(for: url, maxPixelSize: 96) }
        server.scenario = .normal
        _ = try await loader.thumbnail(for: url, maxPixelSize: 96)

        #expect(server.requests.count == 2)
    }
}

/// Whether this test host can write to the Keychain.
private let keychainSaves: Bool = {
    let probe = KeychainTokenStore(service: "test.probe.\(UUID().uuidString)")
    defer { probe.delete(account: "probe") }
    return (try? probe.save("x", account: "probe")) != nil
}()

