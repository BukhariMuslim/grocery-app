import Foundation
import SwiftData
import CoreModels

enum OrderSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [StoredOrder.self] }

    @Model
    final class StoredOrder {
        @Attribute(.unique) var id: String
        var placedAt: Date
        var totalMinor: Int
        var currency: String
        var itemCount: Int
        var status: String

        init(id: String, placedAt: Date, totalMinor: Int, currency: String, itemCount: Int, status: String) {
            self.id = id
            self.placedAt = placedAt
            self.totalMinor = totalMinor
            self.currency = currency
            self.itemCount = itemCount
            self.status = status
        }
    }
}

enum OrderMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [OrderSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

typealias StoredOrder = OrderSchemaV1.StoredOrder

/// Keeps recent orders in SwiftData. Fetches and saves run in the actor's own context, off the main actor,
/// and only plain values leave it.
@ModelActor
public actor SwiftDataOrderStore: OrderStore {
    public func recentOrders(limit: Int) throws -> [OrderSummary] {
        var descriptor = FetchDescriptor<StoredOrder>(sortBy: [SortDescriptor(\.placedAt, order: .reverse)])
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor).map(OrderSummary.init)
    }

    public func save(_ orders: [OrderSummary]) throws {
        for order in orders {
            modelContext.insert(StoredOrder(order))
        }
        try modelContext.save()
    }

    /// The app's container. `inMemory` for tests and previews.
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        try makeContainer(ModelConfiguration(isStoredInMemoryOnly: inMemory))
    }

    /// A store in its own file, such as one per customer, so nobody sees another customer's orders.
    public static func makeContainer(url: URL) throws -> ModelContainer {
        try makeContainer(ModelConfiguration(url: url))
    }

    private static func makeContainer(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: OrderSchemaV1.self), migrationPlan: OrderMigrationPlan.self,
                           configurations: configuration)
    }
}

extension StoredOrder {
    convenience init(_ order: OrderSummary) {
        self.init(id: order.id.rawValue, placedAt: order.placedAt,
                  totalMinor: order.total.minorUnits, currency: order.total.currency.code,
                  itemCount: order.itemCount, status: OrderStatusCode.code(for: order.status))
    }
}

extension OrderSummary {
    init(_ stored: StoredOrder) {
        self.init(id: OrderID(rawValue: stored.id), placedAt: stored.placedAt,
                  total: Money(minorUnits: stored.totalMinor, currency: Currency(code: stored.currency)),
                  itemCount: stored.itemCount, status: OrderStatusCode.status(for: stored.status))
    }
}

enum OrderStatusCode {
    static func code(for status: OrderStatus) -> String {
        switch status {
        case .placed: "placed"
        case .picking: "picking"
        case .outForDelivery: "out_for_delivery"
        case .delivered: "delivered"
        case .cancelled: "cancelled"
        case .unknown(let raw): raw
        }
    }

    static func status(for code: String) -> OrderStatus {
        switch code {
        case "placed": .placed
        case "picking": .picking
        case "out_for_delivery": .outForDelivery
        case "delivered": .delivered
        case "cancelled": .cancelled
        default: .unknown(code)
        }
    }
}
