import Foundation
import Observation
import CoreModels
import Checkout
import HTTP
import GroceryAPI
import Storage
import Decorators
import DesignSystem
import SearchFeature
import ProductDetailFeature
import CartFeature
import CheckoutFeature
import OrderHistoryFeature
#if DEBUG
import FakeGroceryAPI
#endif

/// Builds the app's objects and decides how long each one lives. The only place that knows the concrete types.
///
/// - App-wide: the HTTP client, image loader, product cache, analytics, router.
/// - Per signed-in customer: `UserScope` (cart, order store, authenticated client), released at sign-out.
/// - Per flow: a new `CheckoutSession` for each checkout.
/// - Per use: screen models, built by the `make…` methods.
@MainActor
@Observable
public final class AppComposer {
    public let baseURL: URL
    public let httpClient: HTTPClient
    public let imageLoader: ImageLoading
    public let router = Router()
    public private(set) var userScope: UserScope?

    private let productCache = InMemoryProductCache()
    private let analytics: AnalyticsTracking
    private let tracking: DeliveryTracking?
    private let flags: FeatureFlags
    private let isDebug: Bool
    private let tokenStore: KeychainTokenStore?
    private let makeCartStore: @MainActor (CustomerID) -> CartStore
    private let makeOrderStore: @MainActor (CustomerID) -> OrderStore?
    private let locale: Locale
    private let now: @Sendable () -> Date

    /// The outer edges are parameters, so acceptance tests build the real app around fakes.
    public init(httpClient: HTTPClient, baseURL: URL,
         makeCartStore: @escaping @MainActor (CustomerID) -> CartStore = { _ in InMemoryCartStore() },
         makeOrderStore: @escaping @MainActor (CustomerID) -> OrderStore? = { _ in nil },
         tokenStore: KeychainTokenStore? = nil, tracking: DeliveryTracking? = nil,
         analytics: AnalyticsTracking = NoAnalytics(), flags: FeatureFlags = FeatureFlags(),
         isDebug: Bool = AppComposer.buildIsDebug, locale: Locale = .current,
         now: @escaping @Sendable () -> Date = Date.init) {
        self.httpClient = httpClient
        self.baseURL = baseURL
        self.makeCartStore = makeCartStore
        self.makeOrderStore = makeOrderStore
        self.tokenStore = tokenStore
        self.tracking = tracking
        self.analytics = analytics
        self.flags = flags
        self.isDebug = isDebug
        self.locale = locale
        self.now = now
        imageLoader = ThumbnailLoader(client: httpClient)
    }

    /// The app as it runs. Debug talks to the fake server; launch arguments: `-scenario`, `-reset-state`,
    /// `-signed-in`, `-disable-flag <flag>`.
    public static func live(arguments: [String] = ProcessInfo.processInfo.arguments, locale: Locale = .current) -> AppComposer {
        #if DEBUG
        let scenario = value(after: "-scenario", in: arguments).flatMap(FakeGroceryServer.Scenario.init) ?? .normal
        let server = FakeGroceryServer(scenario: scenario)
        let httpClient: HTTPClient = server
        let baseURL = FakeGroceryServer.baseURL
        let tracking: DeliveryTracking? = LegacyDeliveryTrackingAdapter(client: LegacyTrackingClient(server: server))
        #else
        let httpClient: HTTPClient = URLSessionHTTPClient(session: URLSession(configuration: URLSessionHTTPClient.apiConfiguration()))
        let baseURL = URL(string: "https://api.example.com")!
        let tracking: DeliveryTracking? = nil
        #endif

        let resetState = arguments.contains("-reset-state")
        let tokenStore = KeychainTokenStore()
        if resetState { tokenStore.delete(account: User.demo.id.rawValue) }

        let composer = AppComposer(
            httpClient: httpClient, baseURL: baseURL,
            makeCartStore: { customer in
                let url = URL.applicationSupportDirectory.appending(path: "cart-\(customer.rawValue).json")
                if resetState { try? FileManager.default.removeItem(at: url) }
                return FileCartStore(fileURL: url)
            },
            makeOrderStore: { customer in
                let url = URL.applicationSupportDirectory.appending(path: "orders-\(customer.rawValue).store")
                let container = resetState ? try? SwiftDataOrderStore.makeContainer(inMemory: true)
                                           : try? SwiftDataOrderStore.makeContainer(url: url)
                return container.map { SwiftDataOrderStore(modelContainer: $0) }
            },
            tokenStore: tokenStore, tracking: tracking, analytics: LoggerAnalytics(),
            flags: FeatureFlags(arguments: arguments), locale: locale)

        if arguments.contains("-signed-in") {
            composer.signIn(.demo)
        } else {
            composer.restoreSession()
        }
        return composer
    }

    // MARK: Signing in and out

    public func restoreSession() {
        if (try? tokenStore?.token(account: User.demo.id.rawValue)) != nil {
            signIn(.demo)
        }
    }

    public func signIn(_ user: User) {
        try? tokenStore?.save(user.token, account: user.id.rawValue)
        let recommendations: RecommendationLoading = flags.isEnabled(.cartRecommendations)
            ? RemoteRecommendations(client: httpClient, baseURL: baseURL)
            : NoRecommendations()
        userScope = UserScope(user: user, httpClient: httpClient, cartStore: makeCartStore(user.id),
                              orderStore: makeOrderStore(user.id), recommendations: recommendations, locale: locale)
    }

    /// Releases everything that belonged to the customer: cart model, order store, token.
    public func signOut() {
        if let user = userScope?.user { tokenStore?.delete(account: user.id.rawValue) }
        userScope = nil
        router.reset()
    }

    public var cart: CartModel? { userScope?.cart }

    // MARK: Screens

    /// Network first, cached copy when offline, timed in Debug. Nothing outside here knows.
    public func makeProductLoader() -> ProductLoader {
        let remote = RemoteProductLoader(client: httpClient, baseURL: baseURL)
        let loader = FallbackProductLoader(primary: CachingProductLoader(decoratee: remote, cache: productCache),
                                           fallback: LocalProductLoader(cache: productCache))
        return isDebug ? LoggingProductLoader(decoratee: loader) : loader
    }

    public func makeSearchModel() -> SearchModel {
        let router = self.router
        return SearchModel(search: TrackedProductSearch(decoratee: RemoteProductSearch(client: httpClient, baseURL: baseURL),
                                                        analytics: analytics),
                           locale: locale,
                           actions: .init(selectProduct: { router.show(.product($0)) }),
                           prefetcher: ThumbnailPrefetcher(loader: imageLoader))
    }

    public func makeProductDetailModel(id: ProductID) -> ProductDetailModel? {
        guard let cart else { return nil }
        return ProductDetailModel(id: id, loader: makeProductLoader(), cart: cart, locale: locale)
    }

    public func makeCheckoutModel() -> CheckoutModel? {
        guard let scope = userScope else { return nil }
        let session = CheckoutSession()                     // per flow: a new one for each checkout
        let policy = DiscountPolicy(now: { Date() })
        let codes = ["WELCOME10": DiscountCode.percent(10, expires: .distantFuture, minimumSpend: Money(20))]
        let cart = scope.cart
        let router = self.router
        return CheckoutModel(
            session: session,
            slot: SlotPickerModel(session: session, loader: RemoteDeliverySlotLoader(client: httpClient, baseURL: baseURL),
                                  policy: DeliverySlotPolicy(now: now, calendar: DeliverySlotPolicy.storeCalendar()),
                                  itemsTotal: { cart.cart.total }, postcode: "1011 AB", locale: locale),
            payment: PaymentPickerModel(session: session),
            promo: PromoCodeModel(session: session, policy: policy, codes: codes, itemsTotal: { cart.cart.total }),
            placeOrder: PlaceOrderUseCase(orders: RemoteOrderSubmitter(client: scope.authenticatedClient, baseURL: baseURL),
                                          analytics: analytics),
            policy: policy,
            cart: { cart.cart },
            locale: locale,
            onPlaced: { order in
                await cart.clear()
                router.orderPlaced(order.id)
            })
    }

    public func makeOrderHistoryModel() -> OrderHistoryModel? {
        guard let scope = userScope else { return nil }
        let reorder = ReorderService(catalogue: RemoteCatalogueQuery(client: httpClient, baseURL: baseURL))
        let cart = scope.cart
        return OrderHistoryModel(
            loader: RemoteOrderHistory(client: scope.authenticatedClient, baseURL: baseURL), store: scope.orderStore,
            tracking: flags.isEnabled(.deliveryTracking) ? tracking : nil, locale: locale, now: now,
            reorder: { order in
                let past = PastOrder(id: order.id, placedAt: order.placedAt,
                                     lines: order.lines.map { PastOrderLine(productID: $0.productID, name: $0.name, quantity: $0.quantity) })
                await cart.onAppear()
                let result = try await reorder.reorder(past, into: cart.cart)
                await cart.replace(with: result.cart)
                return result
            })
    }

    /// Nil when tracking is off or unavailable (release builds have no tracking service yet).
    public func makeDeliveryTrackerModel() -> DeliveryTrackerModel? {
        guard flags.isEnabled(.deliveryTracking), let tracking else { return nil }
        return DeliveryTrackerModel(tracking: tracking, locale: locale)
    }

    public func makeDeliveryUpdatesModel() -> DeliveryUpdatesModel {
        DeliveryUpdatesModel(permission: SystemNotificationPermission())
    }

    public static var buildIsDebug: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}
