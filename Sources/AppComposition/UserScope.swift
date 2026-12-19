import Foundation
import CoreModels
import Checkout
import HTTP
import GroceryAPI
import Storage
import CartFeature
import CheckoutFeature
import OrderHistoryFeature

public nonisolated struct User: Hashable, Sendable {
    public let id: CustomerID
    public let name: String
    public let token: String

    /// The app has no real accounts: signing in uses this demo customer.
    public static let demo = User(id: "demo", name: "Demo Customer", token: "demo-token")
}

/// The app-wide services `AppComposer` and each `UserScope` build screens from.
struct AppServices {
    let httpClient: HTTPClient
    /// The grocery API through `httpClient`, for requests that need no customer.
    let api: GroceryAPIClient
    let router: Router
    let analytics: AnalyticsTracking
    /// Nil when the delivery-tracking flag is off or there's no tracking service.
    let tracking: DeliveryTracking?
    let preferences: Preferences?
    let locale: Locale
    let now: @Sendable () -> Date
}

/// Everything that belongs to the signed-in customer. Created at sign-in and released at sign-out,
/// so the next person to sign in on this device starts clean.
///
/// Screens that need a customer are built here, so they can't be asked for while nobody is signed in.
@MainActor
public final class UserScope {
    /// Until the app asks for an address, the demo customer's postcode.
    static let demoPostcode = "1011 AB"

    public let user: User
    public let cart: CartModel
    public let orderStore: OrderStore?
    /// Requests that need the customer's token: orders, placing an order.
    public let authenticatedClient: HTTPClient
    /// The grocery API through `authenticatedClient`.
    private let authenticatedAPI: GroceryAPIClient
    private let services: AppServices

    init(user: User, services: AppServices, cartStore: CartStore, orderStore: OrderStore?,
         recommendations: RecommendationLoading) {
        self.user = user
        self.services = services
        self.orderStore = orderStore
        cart = CartModel(store: cartStore, recommendations: recommendations, locale: services.locale)
        let token = user.token
        authenticatedClient = AuthenticatedHTTPClient(decoratee: services.httpClient, tokenProvider: { token })
        authenticatedAPI = services.api.sending(through: authenticatedClient)
    }

    /// The saved delivery postcode, read for each checkout so a change applies to the next one.
    public var deliveryPostcode: String { services.preferences?.deliveryPostcode ?? Self.demoPostcode }

    public func makeCheckoutModel() -> CheckoutModel {
        let session = CheckoutSession()                     // per flow: a new one for each checkout
        let policy = DiscountPolicy(now: services.now)
        let cart = self.cart
        let router = services.router
        let placer = RemoteOrderPlacer(api: authenticatedAPI)
        return CheckoutModel(
            session: session,
            slot: SlotPickerModel(session: session,
                                  loader: RemoteDeliverySlotLoader(api: services.api),
                                  policy: DeliverySlotPolicy(now: services.now, calendar: DeliverySlotPolicy.storeCalendar()),
                                  itemsTotal: { cart.cart.total }, postcode: deliveryPostcode, locale: services.locale),
            payment: PaymentPickerModel(session: session),
            promo: PromoCodeModel(session: session, policy: policy, codes: DiscountCode.known, itemsTotal: { cart.cart.total }),
            placeOrder: PlaceOrderUseCase(orders: RemoteOrderSubmitter(placer: placer),
                                          analytics: services.analytics),
            policy: policy,
            cart: { cart.cart },
            locale: services.locale,
            onPlaced: { order in
                await cart.clear()
                router.orderPlaced(order.id)
            })
    }

    public func makeOrderHistoryModel() -> OrderHistoryModel {
        let reorder = ReorderService(catalogue: RemoteCatalogueQuery(
            availability: RemoteAvailability(api: services.api)))
        let cart = self.cart
        return OrderHistoryModel(
            loader: RemoteOrderHistory(api: authenticatedAPI), store: orderStore,
            tracking: services.tracking, locale: services.locale, now: services.now,
            reorder: { order in
                let past = PastOrder(id: order.id, placedAt: order.placedAt,
                                     lines: order.lines.map { PastOrderLine(productID: $0.productID, name: $0.name, quantity: $0.quantity) })
                await cart.onAppear()
                let result = try await reorder.reorder(past, into: cart.cart)
                await cart.replace(with: result.cart)
                return result
            })
    }
}
