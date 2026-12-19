import Foundation

/// Products kept on the device, so a product screen still works offline.
public protocol ProductCache: Sendable {
    func save(_ product: Product) async throws
    func product(_ id: ProductID) async throws -> Product?
}

/// Products to suggest for a cart. Absent (a null object) when the feature is off.
public protocol RecommendationLoading: Sendable {
    func recommendations(for cart: Cart) async throws -> [Product]
}

/// Recommends nothing. Used when recommendations are turned off, so the cart never checks for nil.
public struct NoRecommendations: RecommendationLoading {
    public init() {}
    public func recommendations(for cart: Cart) async throws -> [Product] { [] }
}

/// Where an order is on its way to the customer.
public enum DeliveryStatus: Hashable, Sendable {
    case picking
    case outForDelivery(eta: Date?)
    case delivered
    case unknown
}

public enum TrackingError: Error, Equatable, Sendable {
    case unknown
}

/// Live delivery status, in the app's own types and async style.
public protocol DeliveryTracking: Sendable {
    func status(of order: OrderID) async throws -> DeliveryStatus
}

extension DeliveryTracking {
    /// The order's status now and after each `interval`, until it's delivered or the caller stops listening.
    /// A failed check is skipped; the next one tries again.
    public func updates(for order: OrderID, every interval: Duration = .seconds(30)) -> AsyncStream<DeliveryStatus> {
        AsyncStream { continuation in
            let polling = Task {
                while !Task.isCancelled {
                    if let status = try? await status(of: order) {
                        continuation.yield(status)
                        if status == .delivered { break }
                    }
                    try? await Task.sleep(for: interval)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in polling.cancel() }   // the listener stopped: stop polling
        }
    }
}
