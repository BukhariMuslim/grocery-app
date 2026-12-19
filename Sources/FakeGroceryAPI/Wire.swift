import Foundation

// The server's side of the JSON contract. Deliberately separate from GroceryAPI's DTOs, even where they look alike:
// this stands in for a backend the app doesn't share code with, and the two sides differ where that matters (the
// server accepts orders from older apps that send no delivery option). What they share is the JSON, and the contract
// tests in GroceryAPITests pin it: every endpoint decodes what this server sends with the app's real mappers.

struct ProductDTO: Codable {
    let id: String
    let name: String
    let priceMinor: Int
    let wasPriceMinor: Int?
    let currency: String
    let stock: Int
    let imageURL: URL?

    enum CodingKeys: String, CodingKey {
        case id, name, currency, stock
        case priceMinor = "price_minor"
        case wasPriceMinor = "was_price_minor"
        case imageURL = "image_url"
    }

    func with(stock: Int) -> ProductDTO {
        ProductDTO(id: id, name: name, priceMinor: priceMinor, wasPriceMinor: wasPriceMinor,
                   currency: currency, stock: max(0, stock), imageURL: imageURL)
    }
}

struct AvailabilityDTO: Codable {
    let id: String
    let stock: Int
    let priceMinor: Int
    let currency: String
    enum CodingKeys: String, CodingKey {
        case id, stock, currency
        case priceMinor = "price_minor"
    }
}

struct DeliverySlotDTO: Codable {
    let id: String
    let start: Date
    let end: Date
    let feeMinor: Int
    let currency: String
    let available: Bool
    enum CodingKeys: String, CodingKey {
        case id, start, end, currency, available
        case feeMinor = "fee_minor"
    }
}

struct OrderLineDTO: Codable {
    let productID: String
    let name: String
    let quantity: Int
    let unitPriceMinor: Int
    enum CodingKeys: String, CodingKey {
        case name, quantity
        case productID = "product_id"
        case unitPriceMinor = "unit_price_minor"
    }
}

struct OrderDTO: Codable {
    let id: String
    let placedAt: Date
    let status: String
    let currency: String
    let deliveryFeeMinor: Int
    var discountMinor: Int? = nil
    let slotID: String?
    let lines: [OrderLineDTO]
    enum CodingKeys: String, CodingKey {
        case id, status, currency, lines
        case placedAt = "placed_at"
        case deliveryFeeMinor = "delivery_fee_minor"
        case discountMinor = "discount_minor"
        case slotID = "slot_id"
    }
}

struct OrderPageDTO: Codable {
    let items: [OrderDTO]
    let nextCursor: String?
    enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
    }
}

struct PlaceOrderRequestDTO: Codable {
    struct Line: Codable {
        let productID: String
        let quantity: Int
        enum CodingKeys: String, CodingKey {
            case quantity
            case productID = "product_id"
        }
    }
    let slotID: String
    let delivery: String?           // older apps don't send it: standard
    let discountCode: String?
    let lines: [Line]
    enum CodingKeys: String, CodingKey {
        case lines, delivery
        case slotID = "slot_id"
        case discountCode = "discount_code"
    }
}

enum GroceryJSONCoders {
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) { return date }
            return try Date.ISO8601FormatStyle().parse(string)
        }
        return decoder
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

enum Fixtures {
    private struct Catalogue: Decodable { let products: [ProductDTO] }
    private struct Orders: Decodable { let orders: [OrderDTO] }

    static func catalogue() -> [ProductDTO] {
        load(Catalogue.self, "catalogue").products
    }

    static func orders() -> [OrderDTO] {
        load(Orders.self, "orders").orders
    }

    private static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let value = try? GroceryJSONCoders.decoder.decode(T.self, from: data) else {
            preconditionFailure("Fixture \(name).json is missing or invalid")
        }
        return value
    }
}
