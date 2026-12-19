import Foundation
import CoreModels

// The API's wire format. Only this module knows these shapes; mappers turn them into CoreModels types.
// FakeGroceryAPI has its own copy on purpose (see Wire.swift); the contract tests keep the two in step.

struct ProductDTO: Codable, Equatable {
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

    func toDomain() -> Product {
        let currency = Currency(code: currency)
        return Product(
            id: ProductID(rawValue: id),
            name: name,
            price: Money(minorUnits: priceMinor, currency: currency),
            wasPrice: wasPriceMinor.map { Money(minorUnits: $0, currency: currency) },
            stock: stock,
            imageURL: imageURL
        )
    }
}

/// Decodes one element, or nothing if it's malformed, so one bad item doesn't fail the whole list.
struct Lossy<Element: Decodable>: Decodable {
    let value: Element?
    init(from decoder: Decoder) throws {
        value = try? Element(from: decoder)
    }
}

struct SearchPageDTO: Decodable {
    let items: [Lossy<ProductDTO>]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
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

    func toDomain() -> DeliverySlot {
        DeliverySlot(id: DeliverySlotID(rawValue: id), start: start, end: end,
                     fee: Money(minorUnits: feeMinor, currency: Currency(code: currency)), isAvailable: available)
    }
}

/// Order statuses as the API spells them. Unknown values decode to `.unknown(raw)`.
struct OrderStatusDTO: Codable, Equatable {
    let raw: String

    init(from decoder: Decoder) throws {
        raw = try decoder.singleValueContainer().decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    init(_ status: OrderStatus) {
        switch status {
        case .placed: raw = "placed"
        case .picking: raw = "picking"
        case .outForDelivery: raw = "out_for_delivery"
        case .delivered: raw = "delivered"
        case .cancelled: raw = "cancelled"
        case .unknown(let value): raw = value
        }
    }

    var status: OrderStatus {
        switch raw {
        case "placed": .placed
        case "picking": .picking
        case "out_for_delivery": .outForDelivery
        case "delivered": .delivered
        case "cancelled": .cancelled
        default: .unknown(raw)
        }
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
    let status: OrderStatusDTO
    let currency: String
    let deliveryFeeMinor: Int
    let discountMinor: Int?         // older orders have none
    let slotID: String?
    let lines: [OrderLineDTO]

    enum CodingKeys: String, CodingKey {
        case id, status, currency, lines
        case placedAt = "placed_at"
        case deliveryFeeMinor = "delivery_fee_minor"
        case discountMinor = "discount_minor"
        case slotID = "slot_id"
    }

    func toDomain() -> Order {
        let currency = Currency(code: currency)
        return Order(
            id: OrderID(rawValue: id),
            placedAt: placedAt,
            lines: lines.map {
                CartLine(productID: ProductID(rawValue: $0.productID), name: $0.name,
                         unitPrice: Money(minorUnits: $0.unitPriceMinor, currency: currency), quantity: $0.quantity)
            },
            deliveryFee: Money(minorUnits: deliveryFeeMinor, currency: currency),
            discount: Money(minorUnits: discountMinor ?? 0, currency: currency),
            status: status.status,
            slotID: slotID.map(DeliverySlotID.init(rawValue:))
        )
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
    let delivery: String
    let discountCode: String?
    let lines: [Line]

    enum CodingKeys: String, CodingKey {
        case lines, delivery
        case slotID = "slot_id"
        case discountCode = "discount_code"
    }
}
