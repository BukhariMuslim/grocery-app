import Foundation
import Testing
import CoreModels
import Checkout
@testable import DesignSystem
@testable import SearchFeature
@testable import ProductDetailFeature
@testable import CartFeature
@testable import CheckoutFeature
@testable import OrderHistoryFeature

private let ireland = Locale(identifier: "en_IE")

@MainActor
@Suite("Search")
struct SearchModelTests {
    @Test("Searches only for the last query typed")
    func debounce() async {
        let search = ProductSearchSpy(pages: [.sample(count: 2)])
        let sut = SearchModel(search: search, locale: ireland, actions: .init(selectProduct: { _ in }), sleep: { _ in await Task.yield() })

        sut.queryChanged("mi")
        sut.queryChanged("mil")
        sut.queryChanged("milk")
        await sut.searchTaskForTesting?.value

        #expect(search.queries == ["milk"])
        #expect(sut.phase == .results)
        #expect(sut.rows.count == 2)
    }

    @Test("Loads the next page once, and stops at the last page")
    func paging() async {
        let search = ProductSearchSpy(pages: [.sample(count: 10, next: "p10"), .sample(count: 3, from: 10)])
        let sut = SearchModel(search: search, locale: ireland, actions: .init(selectProduct: { _ in }), sleep: { _ in })
        sut.queryChanged("")
        await sut.searchTaskForTesting?.value

        await sut.loadNextPage()
        await sut.loadNextPage()

        #expect(sut.rows.count == 13)
        #expect(!sut.hasMore)
        #expect(search.cursors == [nil, "p10"])
    }

    @Test("Shows an offline message when the search fails offline")
    func offline() async {
        let sut = SearchModel(search: ProductSearchSpy(error: .offline), locale: ireland, actions: .init(selectProduct: { _ in }), sleep: { _ in })
        sut.queryChanged("milk")
        await sut.searchTaskForTesting?.value
        #expect(sut.phase == .failed(message: "You're offline."))
    }

    @Test("Row badges follow stock", arguments: [(0, ProductRowViewData.Badge.soldOut), (2, .lowStock(count: 2))])
    func badge(stock: Int, expected: ProductRowViewData.Badge) {
        let product = Product(id: "milk", name: "Milk", price: Money(1.19), stock: stock)
        #expect(ProductRowViewData(product, locale: ireland).badge == expected)
    }
}

@MainActor
@Suite("Product detail")
struct ProductDetailTests {
    @Test("Shows the product after loading")
    func loads() async {
        let sut = ProductDetailModel(id: "milk", loader: ProductLoaderStub(.success(.milk(stock: 10))), cart: CartSpy(), locale: ireland)
        await sut.onAppear()
        guard case .loaded(let data) = sut.state else { Issue.record("Expected loaded"); return }
        #expect(data.price == "€1.19")
        #expect(sut.canAddToCart)
    }

    @Test("Can't add to cart when sold out")
    func soldOut() async {
        let sut = ProductDetailModel(id: "milk", loader: ProductLoaderStub(.success(.milk(stock: 0))), cart: CartSpy(), locale: ireland)
        await sut.onAppear()
        #expect(!sut.canAddToCart)
    }

    @Test("Adds to the cart and says so")
    func adds() async {
        let cart = CartSpy()
        let sut = ProductDetailModel(id: "milk", loader: ProductLoaderStub(.success(.milk(stock: 10))), cart: cart, locale: ireland)
        await sut.onAppear()
        await sut.addToCart()
        #expect(cart.added == ["milk"])
        #expect(sut.addedCount == 1)
    }

    @Test("Shows a message when loading fails")
    func failure() async {
        let sut = ProductDetailModel(id: "milk", loader: ProductLoaderStub(.failure(.serverUnavailable)), cart: CartSpy(), locale: ireland)
        await sut.onAppear()
        guard case .failed = sut.state else { Issue.record("Expected failed state"); return }
    }
}

@MainActor
@Suite("Cart")
struct CartModelTests {
    @Test("Restores the saved cart and saves every change")
    func persists() async throws {
        var saved = Cart()
        try saved.add(.milk(stock: 10), quantity: 2)
        let store = InMemoryCartStore(saved: saved)
        let sut = CartModel(store: store, locale: ireland)

        await sut.onAppear()
        await sut.increment("milk")

        #expect(sut.total == "€3.57")
        #expect(try await store.load()?.quantity(of: "milk") == 3)
    }

    @Test("Decrementing the last one removes the line")
    func decrementRemoves() async throws {
        let sut = CartModel(store: InMemoryCartStore(), locale: ireland)
        try await sut.add(.milk(stock: 10), quantity: 1)
        await sut.decrement("milk")
        #expect(sut.cart.isEmpty)
    }
}

@MainActor
@Suite("Checkout")
struct CheckoutModelTests {
    private func makeSUT(cart: Cart, orders: OrderSubmitting, now: Date = Date(timeIntervalSince1970: 1_800_000_000))
        -> (CheckoutModel, CheckoutSession, PlacedOrders) {
        let session = CheckoutSession()
        let placed = PlacedOrders()
        let policy = DiscountPolicy(now: { now })
        let codes = ["WELCOME10": DiscountCode.percent(10, expires: now.addingTimeInterval(86_400), minimumSpend: Money(20))]
        let sut = CheckoutModel(
            session: session,
            slot: SlotPickerModel(session: session, loader: SlotLoaderStub(), postcode: "1011 AB", locale: ireland),
            payment: PaymentPickerModel(session: session),
            promo: PromoCodeModel(session: session, policy: policy, codes: codes, itemsTotal: { cart.total }),
            placeOrder: PlaceOrderUseCase(orders: orders), policy: policy, cart: { cart }, locale: ireland,
            onPlaced: { placed.orders.append($0) })
        return (sut, session, placed)
    }

    @Test("Needs a slot and a payment method before placing the order")
    func needsChoices() async throws {
        let (sut, session, _) = makeSUT(cart: .sample(), orders: OrderSubmitterStub())
        #expect(!sut.canPlaceOrder)
        session.slot = .sample
        session.paymentMethod = .payOnDelivery
        #expect(sut.canPlaceOrder)
    }

    @Test("Totals include the slot fee and the discount")
    func totals() {
        let (sut, session, _) = makeSUT(cart: .sample(total: 40), orders: OrderSubmitterStub())
        session.slot = .sample                      // €3.99
        sut.promo.code = "welcome10"
        sut.promo.apply()
        #expect(sut.discountText == "−€4.00")
        #expect(sut.totalText == "€39.99")          // 40 − 4 + 3.99
    }

    @Test("Explains which items ran out")
    func outOfStock() async {
        let (sut, session, placed) = makeSUT(cart: .sample(), orders: OrderSubmitterStub(error: CheckoutError.outOfStock(["milk"])))
        session.slot = .sample
        session.paymentMethod = .payOnDelivery
        await sut.placeOrderTapped()
        #expect(sut.errorMessage?.contains("Whole Milk 1L") == true)
        #expect(placed.orders.isEmpty)
    }

    @Test("Reports the placed order")
    func places() async {
        let (sut, session, placed) = makeSUT(cart: .sample(), orders: OrderSubmitterStub())
        session.slot = .sample
        session.paymentMethod = .payOnDelivery
        await sut.placeOrderTapped()
        #expect(placed.orders.map(\.id) == ["A-1001"])
    }
}

@MainActor
@Suite("Order history")
struct OrderHistoryTests {
    @Test("Shows orders and saves them for offline use")
    func loadsAndSaves() async throws {
        let store = OrderStoreSpy()
        let sut = OrderHistoryModel(loader: OrderHistoryStub(.success([.sample])), store: store, locale: ireland,
                                    now: { Date(timeIntervalSince1970: 1_800_000_000) }, reorder: { _ in throw URLError(.unknown) })
        await sut.load()
        guard case .loaded(let rows) = sut.state else { Issue.record("Expected loaded"); return }
        #expect(rows.map(\.title) == ["Order A-1000"])
        #expect(await store.saved.map(\.id) == ["A-1000"])
    }

    @Test("Falls back to saved orders when offline")
    func offlineFallback() async throws {
        let store = OrderStoreSpy(saved: [OrderSummary(.sample)])
        let sut = OrderHistoryModel(loader: OrderHistoryStub(.failure(.offline)), store: store, locale: ireland,
                                    reorder: { _ in throw URLError(.unknown) })
        await sut.load()
        #expect(sut.isShowingSavedOrders)
        guard case .loaded(let rows) = sut.state else { Issue.record("Expected loaded"); return }
        #expect(rows.count == 1)
    }

    @Test("Says which items couldn't be reordered")
    func reorderMessage() async {
        let result = ReorderResult(cart: .sample(), skipped: ["Sourdough Bread"], reduced: [])
        let sut = OrderHistoryModel(loader: OrderHistoryStub(.success([.sample])), store: nil, locale: ireland, reorder: { _ in result })
        await sut.load()
        await sut.reorderTapped("A-1000")
        #expect(sut.reorderMessage == "Added to your cart. Not available: Sourdough Bread.")
    }
}

@Suite("Localization")
struct LocalizationTests {
    static let bundles: [(String, Bundle)] = [
        ("DesignSystem", DesignSystem.Localization.bundle),
        ("SearchFeature", SearchFeature.Localization.bundle),
        ("ProductDetailFeature", ProductDetailFeature.Localization.bundle),
        ("CartFeature", CartFeature.Localization.bundle),
        ("CheckoutFeature", CheckoutFeature.Localization.bundle),
        ("OrderHistoryFeature", OrderHistoryFeature.Localization.bundle),
    ]

    @Test("Every module ships a Dutch translation of every string", arguments: bundles.map(\.0))
    func dutch(module: String) throws {
        let bundle = try #require(Self.bundles.first { $0.0 == module }?.1)
        let path = try #require(bundle.path(forResource: "nl", ofType: "lproj"))
        let dutch = try #require(Bundle(path: path))
        let english = try #require(bundle.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
        let table = try #require(NSDictionary(contentsOfFile: english.path(forResource: "Localizable", ofType: "strings") ?? "") as? [String: String])
        #expect(!table.isEmpty, "\(module) has no English strings table")
        for key in table.keys {
            let value = dutch.localizedString(forKey: key, value: "__missing__", table: "Localizable")
            #expect(value != "__missing__", "\(module): \(key) has no Dutch translation")
        }
    }
}

// MARK: - Doubles and samples

extension Product {
    static func milk(stock: Int) -> Product {
        Product(id: "milk", name: "Whole Milk 1L", price: Money(1.19), stock: stock)
    }
}

extension SearchPage {
    static func sample(count: Int, from start: Int = 0, next: String? = nil) -> SearchPage {
        SearchPage(products: (start..<start + count).map {
            Product(id: ProductID(rawValue: "p\($0)"), name: "Product \($0)", price: Money(1.00), stock: 5)
        }, nextCursor: next)
    }
}

extension Cart {
    static func sample(total: Double = 2.38) -> Cart {
        var cart = Cart()
        try? cart.add("milk", name: "Whole Milk 1L", price: Money(total), quantity: 1)
        return cart
    }
}

extension DeliverySlot {
    static let sample = DeliverySlot(id: "2026-12-18-08", start: Date(timeIntervalSince1970: 1_800_000_000),
                                     end: Date(timeIntervalSince1970: 1_800_007_200), fee: Money(3.99))
}

extension Order {
    static let sample = Order(id: "A-1000", placedAt: Date(timeIntervalSince1970: 1_799_900_000), lines: [
        CartLine(productID: "milk", name: "Whole Milk 1L", unitPrice: Money(1.19), quantity: 2),
        CartLine(productID: "bread", name: "Sourdough Bread", unitPrice: Money(3.20), quantity: 1),
    ], deliveryFee: Money(3.99), status: .delivered)
}

final class ProductSearchSpy: ProductSearch, @unchecked Sendable {
    private var pages: [SearchPage]
    private let error: LoadError?
    private(set) var queries: [String] = []
    private(set) var cursors: [String?] = []

    init(pages: [SearchPage] = [], error: LoadError? = nil) {
        self.pages = pages
        self.error = error
    }

    func search(_ query: String, cursor: String?) async throws(LoadError) -> SearchPage {
        queries.append(query)
        cursors.append(cursor)
        if let error { throw error }
        return pages.isEmpty ? .empty : pages.removeFirst()
    }
}

struct ProductLoaderStub: ProductLoader {
    let result: Result<Product, LoadError>
    init(_ result: Result<Product, LoadError>) { self.result = result }
    func load(_ id: ProductID) async throws(LoadError) -> Product { try result.get() }
}

@MainActor
final class CartSpy: CartAdding {
    private(set) var added: [ProductID] = []
    func add(_ product: Product, quantity: Int) async throws { added.append(product.id) }
}

struct SlotLoaderStub: DeliverySlotLoading {
    func slots(for postcode: String) async throws(LoadError) -> [DeliverySlot] { [.sample] }
}

struct OrderSubmitterStub: OrderSubmitting {
    var error: Error?
    func submit(_ cart: Cart, slot: DeliverySlotID) async throws -> Order {
        if let error { throw error }
        return Order(id: "A-1001", placedAt: .distantPast, lines: cart.lines, slotID: slot)
    }
}

@MainActor
final class PlacedOrders {
    var orders: [Order] = []
}

struct OrderHistoryStub: OrderHistoryLoading {
    let result: Result<[Order], LoadError>
    init(_ result: Result<[Order], LoadError>) { self.result = result }
    func orders(cursor: String?) async throws(LoadError) -> OrderPage { OrderPage(orders: try result.get(), nextCursor: nil) }
}

actor OrderStoreSpy: OrderStore {
    private(set) var saved: [OrderSummary]
    init(saved: [OrderSummary] = []) { self.saved = saved }
    func recentOrders(limit: Int) -> [OrderSummary] { Array(saved.prefix(limit)) }
    func save(_ orders: [OrderSummary]) { saved = orders }
}
