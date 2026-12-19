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
public final class AppComposer {
    public let baseURL: URL
    public let httpClient: HTTPClient
    /// The grocery API every `Remote…` adapter sends through, made once here.
    public let api: GroceryAPIClient
    public let imageLoader: ImageLoading
    public let cart: CartModel

    private let orderStore: OrderStore?
    private let analytics: AnalyticsTracking
    private let locale: Locale
    private let now: @Sendable () -> Date

    /// The outer edges are parameters, so acceptance tests build the real app around fakes.
    public init(httpClient: HTTPClient, baseURL: URL, cartStore: CartStore = InMemoryCartStore(),
                orderStore: OrderStore? = nil, analytics: AnalyticsTracking = NoAnalytics(),
                locale: Locale = .current, now: @escaping @Sendable () -> Date = Date.init) {
        self.httpClient = httpClient
        self.baseURL = baseURL
        api = GroceryAPIClient(client: httpClient, baseURL: baseURL)
        self.orderStore = orderStore
        self.analytics = analytics
        self.locale = locale
        self.now = now
        imageLoader = ThumbnailLoader(client: httpClient)
        cart = CartModel(store: cartStore, locale: locale)
    }

    /// The app as it runs. Debug talks to the fake server; launch arguments: `-scenario`, `-reset-state`.
    public static func live(arguments: [String] = ProcessInfo.processInfo.arguments, locale: Locale = .current) -> AppComposer {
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
        if resetState { try? FileManager.default.removeItem(at: cartURL) }
        let orderStore = (try? SwiftDataOrderStore.makeContainer(inMemory: resetState)).map { SwiftDataOrderStore(modelContainer: $0) }
        return AppComposer(httpClient: httpClient, baseURL: baseURL, cartStore: FileCartStore(fileURL: cartURL),
                           orderStore: orderStore, locale: locale)
    }

    // MARK: Screens

    public func makeSearchModel(onSelect: @escaping @MainActor (ProductID) -> Void) -> SearchModel {
        SearchModel(search: RemoteProductSearch(api: api), locale: locale,
                    actions: .init(selectProduct: onSelect),
                    prefetcher: ThumbnailPrefetcher(loader: imageLoader))
    }

    public func makeProductDetailModel(id: ProductID) -> ProductDetailModel {
        ProductDetailModel(id: id, loader: RemoteProductLoader(api: api), cart: cart, locale: locale)
    }

    public func makeCheckoutModel(onPlaced: @escaping @MainActor (Order) async -> Void) -> CheckoutModel {
        let session = CheckoutSession()
        let policy = DiscountPolicy(now: { Date() })
        let cart = self.cart
        return CheckoutModel(
            session: session,
            slot: SlotPickerModel(session: session, loader: RemoteDeliverySlotLoader(api: api),
                                  policy: DeliverySlotPolicy(now: now, calendar: DeliverySlotPolicy.storeCalendar()),
                                  itemsTotal: { cart.cart.total }, postcode: "1011 AB", locale: locale),
            payment: PaymentPickerModel(session: session),
            promo: PromoCodeModel(session: session, policy: policy, codes: DiscountCode.known, itemsTotal: { cart.cart.total }),
            placeOrder: PlaceOrderUseCase(orders: RemoteOrderSubmitter(placer: RemoteOrderPlacer(api: api)),
                                          analytics: analytics),
            policy: policy,
            cart: { cart.cart },
            locale: locale,
            onPlaced: { order in
                await cart.clear()
                await onPlaced(order)
            })
    }

    public func makeOrderHistoryModel() -> OrderHistoryModel {
        let reorder = ReorderService(catalogue: RemoteCatalogueQuery(availability: RemoteAvailability(api: api)))
        let cart = self.cart
        return OrderHistoryModel(
            loader: RemoteOrderHistory(api: api), store: orderStore, locale: locale, now: now,
            reorder: { order in
                let past = PastOrder(id: order.id, placedAt: order.placedAt,
                                     lines: order.lines.map { PastOrderLine(productID: $0.productID, name: $0.name, quantity: $0.quantity) })
                await cart.onAppear()
                let result = try await reorder.reorder(past, into: cart.cart)
                await cart.replace(with: result.cart)
                return result
            })
    }

    public func makeDeliveryUpdatesModel() -> DeliveryUpdatesModel {
        DeliveryUpdatesModel(permission: SystemNotificationPermission())
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}
