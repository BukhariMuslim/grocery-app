import Foundation
import CoreModels
import HTTP
import CartFeature

public nonisolated struct User: Hashable, Sendable {
    public let id: CustomerID
    public let name: String
    public let token: String

    /// The app has no real accounts: signing in uses this demo customer.
    public static let demo = User(id: "demo", name: "Demo Customer", token: "demo-token")
}

/// Everything that belongs to the signed-in customer. Created at sign-in and released at sign-out,
/// so the next person to sign in on this device starts clean.
@MainActor
public final class UserScope {
    public let user: User
    public let cart: CartModel
    public let orderStore: OrderStore?
    /// Requests that need the customer's token: orders, placing an order.
    public let authenticatedClient: HTTPClient

    init(user: User, httpClient: HTTPClient, cartStore: CartStore, orderStore: OrderStore?,
         recommendations: RecommendationLoading, locale: Locale) {
        self.user = user
        self.orderStore = orderStore
        cart = CartModel(store: cartStore, recommendations: recommendations, locale: locale)
        let token = user.token
        authenticatedClient = AuthenticatedHTTPClient(decoratee: httpClient, tokenProvider: { token })
    }
}
