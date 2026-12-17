import Foundation
import CoreModels
import HTTP
import CartFeature

nonisolated struct User: Hashable, Sendable {
    let id: CustomerID
    let name: String
    let token: String

    /// The app has no real accounts: signing in uses this demo customer.
    static let demo = User(id: "demo", name: "Demo Customer", token: "demo-token")
}

/// Everything that belongs to the signed-in customer. Created at sign-in and released at sign-out,
/// so the next person to sign in on this device starts clean.
@MainActor
final class UserScope {
    let user: User
    let cart: CartModel
    let orderStore: OrderStore?
    /// Requests that need the customer's token: orders, placing an order.
    let authenticatedClient: HTTPClient

    init(user: User, httpClient: HTTPClient, cartStore: CartStore, orderStore: OrderStore?,
         recommendations: RecommendationLoading, locale: Locale) {
        self.user = user
        self.orderStore = orderStore
        cart = CartModel(store: cartStore, recommendations: recommendations, locale: locale)
        let token = user.token
        authenticatedClient = AuthenticatedHTTPClient(decoratee: httpClient, tokenProvider: { token })
    }
}
