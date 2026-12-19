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
/// - Per use: screen models, built by the `make…` methods here and, for screens that need a customer, on `UserScope`.
@MainActor
@Observable
public final class AppComposer {
    public let imageLoader: ImageLoading
    public private(set) var userScope: UserScope?
    public var router: Router { services.router }
    public var baseURL: URL { services.api.baseURL }
    public var httpClient: HTTPClient { services.httpClient }

    /// Shared with each `UserScope`, which builds the signed-in screens from them.
    private let services: AppServices
    private let productCache = InMemoryProductCache()
    private let flags: FeatureFlags
    private let isDebug: Bool
    private let tokenStore: KeychainTokenStore?
    private let makeCartStore: @MainActor (CustomerID) -> CartStore
    private let makeOrderStore: @MainActor (CustomerID) -> OrderStore?

    /// The outer edges are parameters, so acceptance tests build the real app around fakes.
    public init(httpClient: HTTPClient, baseURL: URL,
         makeCartStore: @escaping @MainActor (CustomerID) -> CartStore = { _ in InMemoryCartStore() },
         makeOrderStore: @escaping @MainActor (CustomerID) -> OrderStore? = { _ in nil },
         tokenStore: KeychainTokenStore? = nil, tracking: DeliveryTracking? = nil,
         analytics: AnalyticsTracking = NoAnalytics(), flags: FeatureFlags = FeatureFlags(),
         isDebug: Bool = AppComposer.buildIsDebug, preferences: Preferences? = nil, locale: Locale = .current,
         now: @escaping @Sendable () -> Date = Date.init) {
        services = AppServices(httpClient: httpClient, api: GroceryAPIClient(client: httpClient, baseURL: baseURL),
                               router: Router(), analytics: analytics,
                               tracking: flags.isEnabled(.deliveryTracking) ? tracking : nil,
                               preferences: preferences, locale: locale, now: now)
        self.makeCartStore = makeCartStore
        self.makeOrderStore = makeOrderStore
        self.tokenStore = tokenStore
        self.flags = flags
        self.isDebug = isDebug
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
            // Retries only GETs and requests with an Idempotency-Key (placing an order), so nothing is sent twice.
            httpClient: RetryingHTTPClient(decoratee: httpClient), baseURL: baseURL,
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
            flags: FeatureFlags(arguments: arguments), preferences: Preferences(), locale: locale)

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
            ? RemoteRecommendations(api: services.api)
            : NoRecommendations()
        userScope = UserScope(user: user, services: services, cartStore: makeCartStore(user.id),
                              orderStore: makeOrderStore(user.id), recommendations: recommendations)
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
        let remote = RemoteProductLoader(api: services.api)
        let loader = FallbackProductLoader(primary: CachingProductLoader(decoratee: remote, cache: productCache),
                                           fallback: LocalProductLoader(cache: productCache))
        return isDebug ? LoggingProductLoader(decoratee: loader) : loader
    }

    public func makeSearchModel() -> SearchModel {
        let router = self.router
        return SearchModel(search: TrackedProductSearch(decoratee: RemoteProductSearch(api: services.api),
                                                        analytics: services.analytics),
                           locale: services.locale,
                           actions: .init(selectProduct: { router.show(.product($0)) }),
                           prefetcher: ThumbnailPrefetcher(loader: imageLoader))
    }

    public func makeProductDetailModel(id: ProductID) -> ProductDetailModel? {
        guard let cart else { return nil }
        return ProductDetailModel(id: id, loader: makeProductLoader(), cart: cart, locale: services.locale)
    }

    /// Nil when tracking is off or unavailable (release builds have no tracking service yet).
    public func makeDeliveryTrackerModel() -> DeliveryTrackerModel? {
        guard let tracking = services.tracking else { return nil }
        return DeliveryTrackerModel(tracking: tracking, locale: services.locale)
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
