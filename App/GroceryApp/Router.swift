import Foundation
import Observation
import CoreModels

/// The current tab and each tab's navigation path. The root owns it; screens get closures, never the router.
@MainActor
@Observable
final class Router {
    enum Tab: Hashable { case shop, orders, cart }

    var tab: Tab = .shop
    var shopPath: [Route] = []
    var ordersPath: [Route] = []
    var cartPath: [Route] = []

    func show(_ route: Route) {
        switch route {
        case .product:
            tab = .shop
            shopPath.append(route)
        case .cart:
            tab = .cart
            cartPath = []
        case .checkout:
            tab = .cart
            cartPath = [.checkout]
        case .orderConfirmation:
            tab = .cart
            cartPath = [route]
        case .orders:
            tab = .orders
            ordersPath = []
        }
    }

    /// After an order, back must not return to checkout: the stack becomes just the confirmation.
    func orderPlaced(_ id: OrderID) {
        tab = .cart
        cartPath = [.orderConfirmation(id)]
    }

    func continueShopping() {
        cartPath = []
        tab = .shop
    }

    /// Opens a deep link. Unknown links are ignored and the app stays where it is.
    func open(_ url: URL) {
        guard let route = Route(url: url) else { return }
        if case .product = route {
            tab = .shop
            shopPath = [route]          // a link opens the product on its own, not on top of whatever was open
        } else {
            show(route)
        }
    }

    func reset() {
        tab = .shop
        shopPath = []
        ordersPath = []
        cartPath = []
    }
}
