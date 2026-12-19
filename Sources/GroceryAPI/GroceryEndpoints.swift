import Foundation
import CoreModels
import HTTP

/// Every request the app makes to the grocery API.
public enum GroceryEndpoints {
    public static func search(_ query: String, cursor: String?) -> Endpoint {
        var items = [URLQueryItem(name: "q", value: query)]
        if let cursor { items.append(URLQueryItem(name: "cursor", value: cursor)) }
        return Endpoint(path: "v1/products/search", queryItems: items)
    }

    public static func product(_ id: ProductID) -> Endpoint {
        Endpoint(path: "v1/products/\(id.rawValue)")
    }

    /// Stock and today's price for several products, for reorder and checkout. Never cached.
    public static func availability(_ ids: [ProductID]) -> Endpoint {
        Endpoint(path: "v1/products/availability",
                 queryItems: [URLQueryItem(name: "ids", value: ids.map(\.rawValue).joined(separator: ","))],
                 cachePolicy: .reloadIgnoringLocalCacheData)
    }

    public static func deliverySlots(postcode: String) -> Endpoint {
        Endpoint(path: "v1/delivery-slots", queryItems: [URLQueryItem(name: "postcode", value: postcode)],
                 cachePolicy: .reloadIgnoringLocalCacheData)
    }

    /// Placing an order is a POST, so it carries an idempotency key: retrying it can't charge twice.
    public static func placeOrder(_ body: Data, idempotencyKey: String) -> Endpoint {
        Endpoint(path: "v1/orders", method: "POST", body: body, headers: ["Idempotency-Key": idempotencyKey],
                 cachePolicy: .reloadIgnoringLocalCacheData)
    }

    public static func recommendations(for ids: [ProductID]) -> Endpoint {
        Endpoint(path: "v1/recommendations",
                 queryItems: [URLQueryItem(name: "ids", value: ids.map(\.rawValue).joined(separator: ","))])
    }

    public static func orders(cursor: String?) -> Endpoint {
        Endpoint(path: "v1/orders", queryItems: cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [],
                 cachePolicy: .reloadIgnoringLocalCacheData)
    }
}
