import Foundation
import Synchronization
import CoreModels
import Checkout
import HTTP

/// An in-process grocery API. It answers the same endpoints as the real server from fixture data, keeps stock,
/// places orders and draws product images, so the app and its tests run with no backend.
///
/// Use it as an `HTTPClient`, or through `FakeGroceryURLProtocol` to exercise `URLSessionHTTPClient` too.
public final class FakeGroceryServer: HTTPClient, @unchecked Sendable {
    public enum Scenario: String, Sendable, CaseIterable {
        case normal
        case offline       // every request fails with notConnectedToInternet
        case slow          // every response takes 2 seconds
        case serverError   // every response is 503
    }

    public static let baseURL = URL(string: "https://api.example.com")!

    private struct State {
        var products: [String: ProductDTO]
        var productOrder: [String]
        var orders: [OrderDTO]
        var ordersByKey: [String: OrderDTO]
        var nextOrderNumber: Int
        var scenario: Scenario
        var requestLog: [URLRequest]
    }

    private let state: Mutex<State>
    private let now: @Sendable () -> Date
    private let latency: Duration

    public init(scenario: Scenario = .normal, latency: Duration = .milliseconds(250),
                now: @escaping @Sendable () -> Date = Date.init) {
        let catalogue = Fixtures.catalogue()
        state = Mutex(State(
            products: Dictionary(uniqueKeysWithValues: catalogue.map { ($0.id, $0) }),
            productOrder: catalogue.map(\.id),
            orders: Fixtures.orders(),
            ordersByKey: [:],
            nextOrderNumber: 1001,
            scenario: scenario,
            requestLog: []
        ))
        self.latency = latency
        self.now = now
    }

    public var scenario: Scenario {
        get { state.withLock { $0.scenario } }
        set { state.withLock { $0.scenario = newValue } }
    }

    /// Every request received, oldest first. Useful in tests.
    public var requests: [URLRequest] { state.withLock { $0.requestLog } }

    public func setStock(_ stock: Int, for product: ProductID) {
        state.withLock { $0.products[product.rawValue] = $0.products[product.rawValue].map { $0.with(stock: stock) } }
    }

    // MARK: HTTPClient

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        state.withLock { $0.requestLog.append(request) }
        switch scenario {
        case .offline: throw URLError(.notConnectedToInternet)
        case .slow: try await Task.sleep(for: .seconds(2))
        case .serverError: return response(503, Data())
        case .normal: if latency > .zero { try await Task.sleep(for: latency) }
        }
        return route(request)
    }

    // MARK: Routing

    private func route(_ request: URLRequest) -> (Data, HTTPURLResponse) {
        guard let url = request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return response(400, Data())
        }
        let parts = components.path.split(separator: "/").map(String.init)
        let query = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
        let method = request.httpMethod ?? "GET"

        guard parts.count >= 2, parts[0] == "v1" else { return response(404, Data()) }
        let resource = parts[1]
        let last = parts.count == 3 ? parts[2] : nil

        switch (method, resource, last) {
        case ("GET", "products", "search"?):
            return search(query["q"] ?? "", cursor: query["cursor"])
        case ("GET", "products", "availability"?):
            return availability(ids: (query["ids"] ?? "").split(separator: ",").map(String.init))
        case ("GET", "products", let id?):
            return product(id)
        case ("GET", "images", let file?):
            return image(named: file)
        case ("GET", "delivery-slots", nil):
            return json(200, deliverySlots())
        case ("POST", "orders", nil):
            return placeOrder(request)
        case ("GET", "orders", nil):
            return orders(cursor: query["cursor"])
        case ("GET", "recommendations", nil):
            return recommendations(excluding: Set((query["ids"] ?? "").split(separator: ",").map(String.init)))
        default:
            return response(404, Data())
        }
    }

    private func search(_ query: String, cursor: String?) -> (Data, HTTPURLResponse) {
        let pageSize = 10
        let terms = query.lowercased().split(separator: " ")
        let matches = state.withLock { state in
            state.productOrder.compactMap { state.products[$0] }.filter { product in
                terms.allSatisfy { product.name.lowercased().contains($0) }
            }
        }
        let start = cursor.flatMap { Int($0.dropFirst()) } ?? 0     // cursor "p10" = start at 10
        let page = Array(matches.dropFirst(start).prefix(pageSize))
        let next = start + pageSize < matches.count ? "p\(start + pageSize)" : nil
        return json(200, SearchPageResponse(items: page, nextCursor: next))
    }

    private func product(_ id: String) -> (Data, HTTPURLResponse) {
        guard let product = state.withLock({ $0.products[id] }) else { return response(404, Data()) }
        return json(200, product, headers: ["Cache-Control": "max-age=300"])
    }

    private func availability(ids: [String]) -> (Data, HTTPURLResponse) {
        let items = state.withLock { state in
            ids.compactMap { state.products[$0] }.map {
                AvailabilityDTO(id: $0.id, stock: $0.stock, priceMinor: $0.priceMinor, currency: $0.currency)
            }
        }
        return json(200, items)
    }

    private func deliverySlots() -> [DeliverySlotDTO] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        let today = calendar.startOfDay(for: now())
        let windows = [(8, 399), (10, 499), (14, 399), (18, 499)]
        return (0..<7).flatMap { day -> [DeliverySlotDTO] in   // today too: the app hides slots past the cutoff
            let date = calendar.date(byAdding: .day, value: day, to: today)!
            return windows.enumerated().map { index, window in
                let start = calendar.date(byAdding: .hour, value: window.0, to: date)!
                let id = "\(Self.dayFormatter.string(from: date))-\(String(format: "%02d", window.0))"
                return DeliverySlotDTO(id: id, start: start, end: start.addingTimeInterval(2 * 3600),
                                       feeMinor: window.1, currency: "EUR",
                                       available: (day + index) % 5 != 0)
            }
        }
    }

    /// The server prices delivery with the app's own `Checkout` rules, so the two can't disagree.
    /// An unknown or missing option (older apps don't send one) is standard.
    private static func deliveryFeeMinor(_ delivery: String?, _ itemsTotalMinor: Int, _ slotFeeMinor: Int) -> Int {
        let option: any DeliveryOption = delivery == ExpressDelivery().id ? ExpressDelivery() : StandardDelivery()
        return option.fee(for: Money(minorUnits: itemsTotalMinor, currency: .eur),
                          slotFee: Money(minorUnits: slotFeeMinor, currency: .eur)).minorUnits
    }

    /// The server's own checks, so a stale or modified app can't book a closed slot or claim a discount.
    /// They run the same `DeliverySlotPolicy` and `DiscountPolicy` the app applies before it sends the order.
    private func isBookable(_ slotID: String) -> Bool {
        guard let slot = deliverySlots().first(where: { $0.id == slotID }) else { return false }
        let domain = DeliverySlot(id: DeliverySlotID(rawValue: slot.id), start: slot.start, end: slot.end,
                                  fee: Money(minorUnits: slot.feeMinor, currency: Currency(code: slot.currency)),
                                  isAvailable: slot.available)
        return DeliverySlotPolicy(now: now, calendar: DeliverySlotPolicy.storeCalendar()).isBookable(domain)
    }

    private static let discountCodes = ["WELCOME10": DiscountCode.percent(10, expires: .distantFuture, minimumSpend: Money(20))]

    /// The discount in cents; nil when the code is unknown or `DiscountPolicy` refuses it for these items.
    private func discountMinor(_ code: String, itemsTotalMinor: Int) -> Int? {
        guard let discount = Self.discountCodes[code.uppercased()] else { return nil }
        let items = Money(minorUnits: itemsTotalMinor, currency: .eur)
        guard let discounted = try? DiscountPolicy(now: now).apply(discount, to: items) else { return nil }
        return (items - discounted).minorUnits
    }

    private func placeOrder(_ request: URLRequest) -> (Data, HTTPURLResponse) {
        guard let body = request.httpBody ?? request.bodyStreamData(),
              let order = try? GroceryJSONCoders.decoder.decode(PlaceOrderRequestDTO.self, from: body),
              !order.lines.isEmpty else {
            return response(400, Data())
        }
        let key = request.value(forHTTPHeaderField: "Idempotency-Key") ?? UUID().uuidString
        let slotFee = deliverySlots().first { $0.id == order.slotID }?.feeMinor ?? 399
        let slotIsBookable = isBookable(order.slotID)

        let result: Result<OrderDTO, Refusal> = state.withLock { state in
            if let existing = state.ordersByKey[key] { return .success(existing) }   // a retry gets the order it placed
            guard slotIsBookable else { return .failure(.rejected("slot_unavailable")) }
            let missing = order.lines.filter { (state.products[$0.productID]?.stock ?? 0) < $0.quantity }.map(\.productID)
            guard missing.isEmpty else { return .failure(.outOfStock(OutOfStock(outOfStock: missing))) }
            let itemsTotalMinor = order.lines.reduce(0) { $0 + (state.products[$1.productID]?.priceMinor ?? 0) * $1.quantity }
            var discount = 0
            if let code = order.discountCode {
                guard let minor = self.discountMinor(code, itemsTotalMinor: itemsTotalMinor) else {
                    return .failure(.rejected("discount_rejected"))
                }
                discount = minor
            }

            let lines = order.lines.map { line -> OrderLineDTO in
                let product = state.products[line.productID]!
                state.products[line.productID] = product.with(stock: product.stock - line.quantity)
                return OrderLineDTO(productID: line.productID, name: product.name, quantity: line.quantity,
                                    unitPriceMinor: product.priceMinor)
            }
            let itemsTotal = lines.reduce(0) { $0 + $1.unitPriceMinor * $1.quantity }
            let placed = OrderDTO(id: "A-\(state.nextOrderNumber)", placedAt: now(), status: "placed",
                                  currency: "EUR", deliveryFeeMinor: Self.deliveryFeeMinor(order.delivery, itemsTotal, slotFee),
                                  discountMinor: discount, slotID: order.slotID, lines: lines)
            state.nextOrderNumber += 1
            state.orders.insert(placed, at: 0)
            state.ordersByKey[key] = placed
            return .success(placed)
        }
        switch result {
        case .success(let order): return json(201, order)
        case .failure(.outOfStock(let conflict)): return json(409, conflict)
        case .failure(.rejected(let reason)): return json(422, ["error": reason])
        }
    }

    /// Three in-stock products that aren't in the cart, preferring offers.
    private func recommendations(excluding ids: Set<String>) -> (Data, HTTPURLResponse) {
        let picks = state.withLock { state in
            state.productOrder.compactMap { state.products[$0] }
                .filter { !ids.contains($0.id) && $0.stock > 0 }
                .sorted { ($0.wasPriceMinor != nil ? 0 : 1, $0.id) < ($1.wasPriceMinor != nil ? 0 : 1, $1.id) }
                .prefix(3)
        }
        return json(200, Array(picks))
    }

    /// When an order was placed, for the tracking client. Nil for an unknown order.
    func placedAt(of orderID: String) -> Date? {
        state.withLock { $0.orders.first { $0.id == orderID }?.placedAt }
    }

    private func orders(cursor: String?) -> (Data, HTTPURLResponse) {
        let all = state.withLock { $0.orders.sorted { $0.placedAt > $1.placedAt } }
        let start = cursor.flatMap { Int($0.dropFirst()) } ?? 0
        let page = Array(all.dropFirst(start).prefix(20))
        let next = start + 20 < all.count ? "p\(start + 20)" : nil
        return json(200, OrderPageDTO(items: page, nextCursor: next))
    }

    // MARK: Responses

    private func json<T: Encodable>(_ status: Int, _ value: T, headers: [String: String] = [:]) -> (Data, HTTPURLResponse) {
        let data = (try? GroceryJSONCoders.encoder.encode(value)) ?? Data()
        return response(status, data, headers: headers.merging(["Content-Type": "application/json"]) { $1 })
    }

    private func response(_ status: Int, _ data: Data, headers: [String: String] = [:]) -> (Data, HTTPURLResponse) {
        (data, HTTPURLResponse(url: Self.baseURL, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!)
    }

    private func image(named file: String) -> (Data, HTTPURLResponse) {
        let id = file.replacingOccurrences(of: ".png", with: "")
        guard let data = ProductImageRenderer.png(for: id) else { return response(404, Data()) }
        return response(200, data, headers: ["Content-Type": "image/png", "Cache-Control": "max-age=86400"])
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

private enum Refusal: Error {
    case outOfStock(OutOfStock)
    case rejected(String)
}

private struct OutOfStock: Error, Encodable {
    let outOfStock: [String]
    enum CodingKeys: String, CodingKey { case outOfStock = "out_of_stock" }
}

private struct SearchPageResponse: Encodable {
    let items: [ProductDTO]
    let nextCursor: String?
    enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
    }
}

private extension URLRequest {
    /// URLSession moves `httpBody` into a stream before URL protocols see it.
    func bodyStreamData() -> Data? {
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
