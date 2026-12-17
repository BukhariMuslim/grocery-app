import Foundation
import CoreModels

/// The cart's on-disk shape. Owned by this store only, versioned from the first release.
struct StoredCart: Codable {
    static let currentVersion = 2

    var version: Int
    var lines: [StoredLine]
    var updatedAt: Date

    struct StoredLine: Codable {
        var productID: String
        var name: String
        var quantity: Int
        var unitPriceMinor: Int
        var currency: String
    }

    init(_ cart: Cart) {
        version = Self.currentVersion
        lines = cart.lines.map {
            StoredLine(productID: $0.productID.rawValue, name: $0.name, quantity: $0.quantity,
                       unitPriceMinor: $0.unitPrice.minorUnits, currency: $0.unitPrice.currency.code)
        }
        updatedAt = cart.updatedAt
    }

    func toDomain() -> Cart {
        var cart = Cart(updatedAt: updatedAt)
        for line in lines {
            try? cart.add(ProductID(rawValue: line.productID), name: line.name,
                          price: Money(minorUnits: line.unitPriceMinor, currency: Currency(code: line.currency)),
                          quantity: line.quantity)
        }
        return cart
    }
}

/// Version 1 stored prices as Double euros. Kept so old files still load.
struct StoredCartV1: Decodable {
    struct Line: Decodable {
        var productID: String
        var name: String
        var quantity: Int
        var unitPrice: Double
    }
    var version: Int
    var lines: [Line]
    var updatedAt: Date
}

public enum CartStoreError: Error, Equatable {
    case unsupportedVersion(Int)
}

/// Saves the cart as JSON in Application Support, atomically. An actor, so saves can't interleave.
public actor FileCartStore: CartStore {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> Cart? {
        guard FileManager.default.fileExists(atPath: fileURL.path()) else { return nil }
        let data = try Data(contentsOf: fileURL)
        let header = try Self.decoder.decode(VersionHeader.self, from: data)

        switch header.version {
        case 1:
            let old = try Self.decoder.decode(StoredCartV1.self, from: data)
            let cart = Self.migrate(old)
            try save(cart)                                  // write it back in the current format
            return cart
        case StoredCart.currentVersion:
            return try Self.decoder.decode(StoredCart.self, from: data).toDomain()
        default:
            throw CartStoreError.unsupportedVersion(header.version)
        }
    }

    public func save(_ cart: Cart) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.encoder.encode(StoredCart(cart))
        try data.write(to: fileURL, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path()) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }

    private struct VersionHeader: Decodable { let version: Int }

    private static func migrate(_ old: StoredCartV1) -> Cart {
        var cart = Cart(updatedAt: old.updatedAt)
        for line in old.lines {
            try? cart.add(ProductID(rawValue: line.productID), name: line.name, price: Money(line.unitPrice), quantity: line.quantity)
        }
        return cart
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
