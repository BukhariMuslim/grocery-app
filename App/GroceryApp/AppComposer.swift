import Foundation
import CoreModels
import Checkout
import HTTP
import GroceryAPI
import Storage
import DesignSystem
import SearchFeature
import ProductDetailFeature
import CartFeature
import CheckoutFeature
import OrderHistoryFeature
#if DEBUG
import FakeGroceryAPI
#endif

/// Builds the app's objects. The only place that knows the concrete types.
@MainActor
final class AppComposer {
    let baseURL: URL
    let httpClient: HTTPClient
    let imageLoader: ImageLoading
    let cart: CartModel
    private let orderStore: OrderStore?
    private let locale: Locale

    /// Takes its outer edges (network, disk) as parameters, so acceptance tests can build the real app
    /// around the fake server and in-memory stores.
    init(httpClient: HTTPClient, baseURL: URL, cartStore: CartStore, orderStore: OrderStore?, locale: Locale = .current) {
        self.httpClient = httpClient
        self.baseURL = baseURL
        self.orderStore = orderStore
        self.locale = locale
        imageLoader = ThumbnailLoader(client: httpClient)
        cart = CartModel(store: cartStore, locale: locale)
    }

    /// The app as it runs: the fake server in Debug, launch arguments for tests (`-scenario`, `-reset-state`).
    static func live(arguments: [String] = ProcessInfo.processInfo.arguments, locale: Locale = .current) -> AppComposer {
        #if DEBUG
        let scenario = value(after: "-scenario", in: arguments).flatMap(FakeGroceryServer.Scenario.init) ?? .normal
        let httpClient: HTTPClient = FakeGroceryServer(scenario: scenario)
        let baseURL = FakeGroceryServer.baseURL
        #else
        let httpClient: HTTPClient = URLSessionHTTPClient(session: URLSession(configuration: URLSessionHTTPClient.apiConfiguration()))
        let baseURL = URL(string: "https://api.example.com")!
        #endif

        let resetState = arguments.contains("-reset-state")
        let cartURL = URL.applicationSupportDirectory.appending(path: "cart.json")
        if resetState {
            try? FileManager.default.removeItem(at: cartURL)
        }
        let orderStore = (try? SwiftDataOrderStore.makeContainer(inMemory: resetState)).map { SwiftDataOrderStore(modelContainer: $0) }
        return AppComposer(httpClient: httpClient, baseURL: baseURL, cartStore: FileCartStore(fileURL: cartURL),
                           orderStore: orderStore, locale: locale)
    }

    func makeSearchModel(onSelect: @escaping @MainActor (ProductID) -> Void) -> SearchModel {
        SearchModel(search: RemoteProductSearch(client: httpClient, baseURL: baseURL), locale: locale,
                    actions: .init(selectProduct: onSelect))
    }

    func makeProductDetailModel(id: ProductID) -> ProductDetailModel {
        ProductDetailModel(id: id, loader: RemoteProductLoader(client: httpClient, baseURL: baseURL), cart: cart, locale: locale)
    }

    func makeCheckoutModel(onPlaced: @escaping @MainActor (Order) async -> Void) -> CheckoutModel {
        let session = CheckoutSession()
        let policy = DiscountPolicy(now: { Date() })
        let codes = ["WELCOME10": DiscountCode.percent(10, expires: .distantFuture, minimumSpend: Money(20))]
        let cart = self.cart
        return CheckoutModel(
            session: session,
            slot: SlotPickerModel(session: session, loader: RemoteDeliverySlotLoader(client: httpClient, baseURL: baseURL),
                                  postcode: "1011 AB", locale: locale),
            payment: PaymentPickerModel(session: session),
            promo: PromoCodeModel(session: session, policy: policy, codes: codes, itemsTotal: { cart.cart.total }),
            placeOrder: PlaceOrderUseCase(orders: RemoteOrderSubmitter(client: httpClient, baseURL: baseURL)),
            policy: policy,
            cart: { cart.cart },
            locale: locale,
            onPlaced: { order in
                await cart.clear()
                await onPlaced(order)
            })
    }

    func makeDeliveryUpdatesModel() -> DeliveryUpdatesModel {
        DeliveryUpdatesModel(permission: SystemNotificationPermission())
    }

    func makeOrderHistoryModel() -> OrderHistoryModel {
        let reorder = ReorderService(catalogue: RemoteCatalogueQuery(client: httpClient, baseURL: baseURL))
        let cart = self.cart
        return OrderHistoryModel(
            loader: RemoteOrderHistory(client: httpClient, baseURL: baseURL), store: orderStore, locale: locale,
            reorder: { order in
                let past = PastOrder(id: order.id, placedAt: order.placedAt,
                                     lines: order.lines.map { PastOrderLine(productID: $0.productID, name: $0.name, quantity: $0.quantity) })
                await cart.onAppear()
                let result = try await reorder.reorder(past, into: cart.cart)
                await cart.replace(with: result.cart)
                return result
            })
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}
