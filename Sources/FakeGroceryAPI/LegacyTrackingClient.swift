import Foundation

/// The tracking client's own result type: a numeric state code, as an older SDK would return.
public struct LegacyTrackingInfo: Sendable {
    /// 1 = picking, 2 = out for delivery, 3 = delivered.
    public let stateCode: Int
    public let estimatedArrival: Date?
}

/// A delivery-tracking client written in an older style: completion handlers and its own model.
/// The app doesn't use it directly; an adapter makes it fit the app's `DeliveryTracking` protocol.
///
/// Like some real SDKs, it calls back with neither a value nor an error for an order it doesn't know.
public final class LegacyTrackingClient: @unchecked Sendable {
    private let placedAt: @Sendable (String) -> Date?
    private let now: @Sendable () -> Date

    public init(server: FakeGroceryServer, now: @escaping @Sendable () -> Date = Date.init) {
        self.placedAt = { server.placedAt(of: $0) }
        self.now = now
    }

    public func fetchTracking(orderNumber: String, completion: @escaping @Sendable (LegacyTrackingInfo?, Error?) -> Void) {
        let placedAt = self.placedAt
        let now = self.now
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
            guard let placed = placedAt(orderNumber) else {
                completion(nil, nil)                                   // unknown order: no value, no error
                return
            }
            let minutes = now().timeIntervalSince(placed) / 60
            switch minutes {
            case ..<2: completion(LegacyTrackingInfo(stateCode: 1, estimatedArrival: nil), nil)
            case ..<10: completion(LegacyTrackingInfo(stateCode: 2, estimatedArrival: placed.addingTimeInterval(15 * 60)), nil)
            default: completion(LegacyTrackingInfo(stateCode: 3, estimatedArrival: nil), nil)
            }
        }
    }
}
