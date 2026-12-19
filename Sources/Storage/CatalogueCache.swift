import Foundation
import CoreModels

/// When the cached catalogue is too old to skip the network. A pure rule: no clock or disk inside.
public enum CataloguePolicy {
    public static let maxAge = DateComponents(hour: 6)

    public static func isFresh(savedAt: Date, now: Date, calendar: Calendar) -> Bool {
        guard let expiry = calendar.date(byAdding: maxAge, to: savedAt) else { return false }
        return now < expiry
    }
}

// Course example: `AppComposer` doesn't build `LocalCatalogueLoader` or `FileCatalogueStore` yet. Products are
// cached one at a time by `CachingProductLoader`; a whole-catalogue cache waits for offline search.

/// Answers "is there a fresh catalogue?" without side effects. Clearing is separate and explicit.
public final class LocalCatalogueLoader: Sendable {
    private let store: CatalogueStore
    private let now: @Sendable () -> Date
    private let calendar: Calendar

    public init(store: CatalogueStore, now: @escaping @Sendable () -> Date = Date.init, calendar: Calendar = .current) {
        self.store = store
        self.now = now
        self.calendar = calendar
    }

    public func freshCatalogue() async throws -> [Product]? {
        guard let cached = try await store.load() else { return nil }
        return CataloguePolicy.isFresh(savedAt: cached.savedAt, now: now(), calendar: calendar) ? cached.products : nil
    }
}

/// The catalogue as a JSON file in Caches: it can always be downloaded again.
public actor FileCatalogueStore: CatalogueStore {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> CachedCatalogue? {
        guard FileManager.default.fileExists(atPath: fileURL.path()) else { return nil }
        let stored = try JSONDecoder().decode(StoredCatalogue.self, from: Data(contentsOf: fileURL))
        return CachedCatalogue(products: stored.products.map(\.domain), savedAt: stored.savedAt)
    }

    public func save(_ catalogue: CachedCatalogue) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let stored = StoredCatalogue(products: catalogue.products.map(StoredProduct.init), savedAt: catalogue.savedAt)
        try JSONEncoder().encode(stored).write(to: fileURL, options: .atomic)
    }

    private struct StoredCatalogue: Codable {
        let products: [StoredProduct]
        let savedAt: Date
    }

    private struct StoredProduct: Codable {
        let id: String
        let name: String
        let priceMinor: Int
        let wasPriceMinor: Int?
        let currency: String
        let stock: Int
        let imageURL: URL?

        init(_ product: Product) {
            id = product.id.rawValue
            name = product.name
            priceMinor = product.price.minorUnits
            wasPriceMinor = product.wasPrice?.minorUnits
            currency = product.price.currency.code
            stock = product.stock
            imageURL = product.imageURL
        }

        var domain: Product {
            let currency = Currency(code: currency)
            return Product(id: ProductID(rawValue: id), name: name, price: Money(minorUnits: priceMinor, currency: currency),
                           wasPrice: wasPriceMinor.map { Money(minorUnits: $0, currency: currency) }, stock: stock, imageURL: imageURL)
        }
    }
}
