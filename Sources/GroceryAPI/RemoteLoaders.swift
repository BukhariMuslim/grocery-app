import Foundation
import CoreModels
import HTTP

/// One grocery API: the HTTP client to send through and the base URL. Made once by the composition root and passed
/// to every `Remote…` adapter, so where the API lives is decided in one place. Sends an endpoint and maps transport
/// errors to `LoadError`.
public struct GroceryAPIClient: Sendable {
    public let client: HTTPClient
    public let baseURL: URL

    public init(client: HTTPClient, baseURL: URL) {
        self.client = client
        self.baseURL = baseURL
    }

    /// The same API, sending through another client (one that signs requests, say).
    public func sending(through client: HTTPClient) -> GroceryAPIClient {
        GroceryAPIClient(client: client, baseURL: baseURL)
    }

    func send(_ endpoint: Endpoint) async throws(LoadError) -> (Data, HTTPURLResponse) {
        do {
            return try await client.data(for: endpoint.request(baseURL: baseURL))
        } catch {
            throw LoadError(error)
        }
    }
}

public final class RemoteProductLoader: ProductLoader {
    private let api: GroceryAPIClient

    public init(api: GroceryAPIClient) {
        self.api = api
    }

    public func load(_ id: ProductID) async throws(LoadError) -> Product {
        let (data, response) = try await api.send(GroceryEndpoints.product(id))
        return try ResponseMapper.decode(ProductDTO.self, from: data, response).toDomain()
    }
}

public final class RemoteProductSearch: ProductSearch {
    private let api: GroceryAPIClient

    public init(api: GroceryAPIClient) {
        self.api = api
    }

    public func search(_ query: String, cursor: String?) async throws(LoadError) -> SearchPage {
        let (data, response) = try await api.send(GroceryEndpoints.search(query, cursor: cursor))
        let dto = try ResponseMapper.decode(SearchPageDTO.self, from: data, response)
        return SearchPage(products: dto.items.compactMap(\.value).map { $0.toDomain() }, nextCursor: dto.nextCursor)
    }
}

public final class RemoteDeliverySlotLoader: DeliverySlotLoading {
    private let api: GroceryAPIClient

    public init(api: GroceryAPIClient) {
        self.api = api
    }

    public func slots(for postcode: String) async throws(LoadError) -> [DeliverySlot] {
        let (data, response) = try await api.send(GroceryEndpoints.deliverySlots(postcode: postcode))
        return try ResponseMapper.decode([DeliverySlotDTO].self, from: data, response).map { $0.toDomain() }
    }
}

public final class RemoteOrderHistory: OrderHistoryLoading {
    private let api: GroceryAPIClient

    public init(api: GroceryAPIClient) {
        self.api = api
    }

    public func orders(cursor: String?) async throws(LoadError) -> OrderPage {
        let (data, response) = try await api.send(GroceryEndpoints.orders(cursor: cursor))
        let dto = try ResponseMapper.decode(OrderPageDTO.self, from: data, response)
        return OrderPage(orders: dto.items.map { $0.toDomain() }, nextCursor: dto.nextCursor)
    }
}

public final class RemoteRecommendations: RecommendationLoading {
    private let api: GroceryAPIClient

    public init(api: GroceryAPIClient) {
        self.api = api
    }

    public func recommendations(for cart: Cart) async throws -> [Product] {
        let (data, response) = try await api.send(GroceryEndpoints.recommendations(for: cart.lines.map(\.productID)))
        return try ResponseMapper.decode([ProductDTO].self, from: data, response).map { $0.toDomain() }
    }
}

/// Current stock and price for products, never from cache. `RemoteCatalogueQuery` in AppComposition adapts it for reorder.
public final class RemoteAvailability: Sendable {
    private let api: GroceryAPIClient

    public init(api: GroceryAPIClient) {
        self.api = api
    }

    public func availability(of products: [ProductID]) async throws -> [ProductID: (stock: Int, price: Money)] {
        let (data, response) = try await api.send(GroceryEndpoints.availability(products))
        let items = try ResponseMapper.decode([AvailabilityDTO].self, from: data, response)
        return Dictionary(uniqueKeysWithValues: items.map {
            (ProductID(rawValue: $0.id), (stock: $0.stock, price: Money(minorUnits: $0.priceMinor, currency: Currency(code: $0.currency))))
        })
    }
}

/// An order to place, in the API's terms.
public struct NewOrder: Sendable {
    public let cart: Cart
    public let slot: DeliverySlotID
    /// "standard" or "express"; the server prices delivery from it.
    public let deliveryOptionID: String
    public let discountCode: String?

    public init(cart: Cart, slot: DeliverySlotID, deliveryOptionID: String, discountCode: String? = nil) {
        self.cart = cart
        self.slot = slot
        self.deliveryOptionID = deliveryOptionID
        self.discountCode = discountCode
    }
}

/// Why the server refused an order (409 or 422). Anything else fails as a `LoadError`.
public enum OrderRefusal: Error, Equatable, Sendable {
    case outOfStock([ProductID])
    case slotUnavailable
    case discountRejected
}

/// Places orders. Each order gets an idempotency key, so a retried request can't place it twice.
/// Knows the API, not checkout's rules: `RemoteOrderSubmitter` in AppComposition adapts it to `OrderSubmitting`.
public final class RemoteOrderPlacer: Sendable {
    private let api: GroceryAPIClient
    private let makeIdempotencyKey: @Sendable () -> String

    public init(api: GroceryAPIClient, makeIdempotencyKey: @escaping @Sendable () -> String = { UUID().uuidString }) {
        self.api = api
        self.makeIdempotencyKey = makeIdempotencyKey
    }

    public func place(_ order: NewOrder) async throws -> Order {
        let body = PlaceOrderRequestDTO(
            slotID: order.slot.rawValue,
            delivery: order.deliveryOptionID,
            discountCode: order.discountCode,
            lines: order.cart.lines.map { .init(productID: $0.productID.rawValue, quantity: $0.quantity) }
        )
        let data = try GroceryJSON.encoder().encode(body)
        let (responseData, response) = try await api.send(GroceryEndpoints.placeOrder(data, idempotencyKey: makeIdempotencyKey()))
        if response.statusCode == 409 {
            throw OrderRefusal.outOfStock(try decodeOutOfStock(responseData))
        }
        if response.statusCode == 422 {
            struct Refusal: Decodable { let error: String }
            switch (try? GroceryJSON.decoder().decode(Refusal.self, from: responseData))?.error {
            case "slot_unavailable": throw OrderRefusal.slotUnavailable
            case "discount_rejected": throw OrderRefusal.discountRejected
            default: throw LoadError(status: 422)
            }
        }
        return try ResponseMapper.decode(OrderDTO.self, from: responseData, response, success: 201).toDomain()
    }

    private func decodeOutOfStock(_ data: Data) throws -> [ProductID] {
        struct Conflict: Decodable { let outOfStock: [String]; enum CodingKeys: String, CodingKey { case outOfStock = "out_of_stock" } }
        let conflict = try? GroceryJSON.decoder().decode(Conflict.self, from: data)
        return (conflict?.outOfStock ?? []).map(ProductID.init(rawValue:))
    }
}
