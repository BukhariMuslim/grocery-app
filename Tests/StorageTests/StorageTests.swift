import Foundation
import Testing
import CoreModels
import Storage

func uniqueTemporaryDirectory() throws -> URL {
    let url = URL.temporaryDirectory.appending(path: "StorageTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

enum CartStoreKind: CaseIterable, Sendable {
    case inMemory, file

    func make() throws -> any CartStore {
        switch self {
        case .inMemory: InMemoryCartStore()
        case .file: FileCartStore(fileURL: try uniqueTemporaryDirectory().appending(path: "cart.json"))
        }
    }
}

extension Cart {
    static func sample(items: Int) -> Cart {
        var cart = Cart(updatedAt: Date(timeIntervalSince1970: 1_800_000_000))
        for index in 0..<items {
            try? cart.add(ProductID(rawValue: "p\(index)"), name: "Product \(index)", price: Money(1.19), quantity: index + 1)
        }
        return cart
    }
}

@Suite("CartStore contract")
struct CartStoreContractTests {
    @Test("Loads nothing when empty", arguments: CartStoreKind.allCases)
    func emptyLoad(kind: CartStoreKind) async throws {
        #expect(try await kind.make().load() == nil)
    }

    @Test("Loads what was saved", arguments: CartStoreKind.allCases)
    func roundTrip(kind: CartStoreKind) async throws {
        let sut = try kind.make()
        try await sut.save(.sample(items: 3))
        #expect(try await sut.load() == .sample(items: 3))
    }

    @Test("Saving again replaces the previous cart", arguments: CartStoreKind.allCases)
    func overwrite(kind: CartStoreKind) async throws {
        let sut = try kind.make()
        try await sut.save(.sample(items: 3))
        try await sut.save(.sample(items: 1))
        #expect(try await sut.load() == .sample(items: 1))
    }

    @Test("Deleting an empty store succeeds", arguments: CartStoreKind.allCases)
    func deleteEmpty(kind: CartStoreKind) async throws {
        let sut = try kind.make()
        try await sut.delete()
        #expect(try await sut.load() == nil)
    }
}

@Suite("FileCartStore")
final class FileCartStoreTests {
    private let directory: URL

    init() throws { directory = try uniqueTemporaryDirectory() }
    deinit { try? FileManager.default.removeItem(at: directory) }

    @Test("Throws when the file is corrupt")
    func corruptFile() async throws {
        let url = directory.appending(path: "cart.json")
        try Data("not json".utf8).write(to: url)
        await #expect(throws: DecodingError.self) { try await FileCartStore(fileURL: url).load() }
    }

    @Test("Loads a version 1 file and writes it back as version 2")
    func migratesV1() async throws {
        let url = directory.appending(path: "cart.json")
        let v1 = #"{"version":1,"updatedAt":"2026-12-01T10:00:00Z","lines":[{"productID":"milk","name":"Whole Milk 1L","quantity":2,"unitPrice":1.19}]}"#
        try Data(v1.utf8).write(to: url)

        let cart = try await FileCartStore(fileURL: url).load()

        #expect(cart?.total == Money(2.38))
        let rewritten = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(rewritten?["version"] as? Int == 2)
    }

    @Test("Refuses a file written by a newer app version")
    func newerVersion() async throws {
        let url = directory.appending(path: "cart.json")
        try Data(#"{"version":9}"#.utf8).write(to: url)
        await #expect(throws: CartStoreError.unsupportedVersion(9)) { try await FileCartStore(fileURL: url).load() }
    }
}

@Suite("SwiftDataOrderStore")
struct SwiftDataOrderStoreTests {
    private func makeSUT() throws -> SwiftDataOrderStore {
        SwiftDataOrderStore(modelContainer: try SwiftDataOrderStore.makeContainer(inMemory: true))
    }

    private func summary(_ id: OrderID, day: Int) -> OrderSummary {
        OrderSummary(id: id, placedAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(day) * 86_400),
                     total: Money(12.5), itemCount: 3, status: .delivered)
    }

    @Test("Returns the newest orders first, up to the limit")
    func newestFirst() async throws {
        let sut = try makeSUT()
        try await sut.save([summary("A-1", day: 1), summary("A-3", day: 3), summary("A-2", day: 2)])
        #expect(try await sut.recentOrders(limit: 2).map(\.id) == ["A-3", "A-2"])
    }

    @Test("Saving an order again updates it instead of duplicating")
    func upsert() async throws {
        let sut = try makeSUT()
        try await sut.save([summary("A-1", day: 1)])
        try await sut.save([OrderSummary(id: "A-1", placedAt: summary("A-1", day: 1).placedAt, total: Money(12.5), itemCount: 3, status: .unknown("substituted"))])
        let orders = try await sut.recentOrders(limit: 10)
        #expect(orders.count == 1)
        #expect(orders.first?.status == .unknown("substituted"))
    }

    @Test("Each customer's file keeps their own orders")
    func perCustomer() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func store(_ customer: String) throws -> SwiftDataOrderStore {
            SwiftDataOrderStore(modelContainer: try SwiftDataOrderStore.makeContainer(url: folder.appending(path: "orders-\(customer).store")))
        }

        try await store("ann").save([summary("A-1", day: 1)])

        #expect(try await store("bob").recentOrders(limit: 10).isEmpty)
        #expect(try await store("ann").recentOrders(limit: 10).map(\.id) == ["A-1"])
    }
}

@Suite("Catalogue cache")
struct CatalogueCacheTests {
    private let saved = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test("Fresh for six hours", arguments: [(21_599, true), (21_600, false), (21_601, false)])   // 6 h = 21,600 s
    func freshness(secondsLater: Int, expected: Bool) {
        #expect(CataloguePolicy.isFresh(savedAt: saved, now: saved.addingTimeInterval(TimeInterval(secondsLater)),
                                        calendar: calendar) == expected)
    }

    @Test("Returns cached products only while fresh, and never deletes them")
    func loader() async throws {
        let store = FileCatalogueStore(fileURL: try uniqueTemporaryDirectory().appending(path: "catalogue.json"))
        let product = Product(id: "milk", name: "Whole Milk 1L", price: Money(1.19), wasPrice: Money(1.39), stock: 4)
        try await store.save(CachedCatalogue(products: [product], savedAt: saved))

        let fresh = LocalCatalogueLoader(store: store, now: { [saved] in saved.addingTimeInterval(60) }, calendar: calendar)
        let stale = LocalCatalogueLoader(store: store, now: { [saved] in saved.addingTimeInterval(7 * 3600) }, calendar: calendar)

        #expect(try await fresh.freshCatalogue() == [product])
        #expect(try await stale.freshCatalogue() == nil)
        #expect(try await store.load()?.products == [product])
    }
}

@Suite("Preferences")
struct PreferencesTests {
    @Test("Substitutions default to on; onboarding to not seen")
    func defaults() throws {
        let sut = Preferences(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        #expect(sut.prefersSubstitutions)
        #expect(!sut.hasSeenOnboarding)
    }

    @Test("Keeps what was set")
    func persists() throws {
        let suite = UUID().uuidString
        Preferences(defaults: try #require(UserDefaults(suiteName: suite))).deliveryPostcode = "1011 AB"
        #expect(Preferences(defaults: try #require(UserDefaults(suiteName: suite))).deliveryPostcode == "1011 AB")
    }
}
