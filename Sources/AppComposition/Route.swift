import Foundation
import CoreModels

/// Everywhere the app can go, as values. Views ask for a route; the router changes the path.
public nonisolated enum Route: Hashable, Sendable {
    case product(ProductID)
    case cart
    case checkout
    case orderConfirmation(OrderID)
    case orders
}

nonisolated extension Route {
    /// Deep links, push notifications and universal links all come through here.
    /// `grocery://product/42`, `https://example.com/product/42`, `grocery://cart`, `https://example.com/orders/A-1001`.
    public init?(url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        let segments: [String]
        switch url.scheme {
        case "grocery": segments = [url.host() ?? ""] + parts
        case "https" where url.host() == "example.com": segments = parts
        default: return nil
        }

        switch segments.first {
        case "product" where segments.count == 2:
            self = .product(ProductID(rawValue: segments[1]))
        case "cart" where segments.count == 1:
            self = .cart
        case "orders" where segments.count == 1:
            self = .orders
        case "orders" where segments.count == 2:
            self = .orderConfirmation(OrderID(rawValue: segments[1]))
        default:
            return nil
        }
    }
}
