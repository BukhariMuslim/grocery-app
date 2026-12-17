#if DEBUG
import Foundation
import CoreModels
import FakeGroceryAPI

/// Makes the callback-based tracking client fit the app's `DeliveryTracking` protocol.
/// The only file that knows the client's types; replacing the client means a new adapter, nothing else.
public nonisolated struct LegacyDeliveryTrackingAdapter: DeliveryTracking {
    let client: LegacyTrackingClient

    public init(client: LegacyTrackingClient) {
        self.client = client
    }

    public func status(of order: OrderID) async throws -> DeliveryStatus {
        let info: LegacyTrackingInfo = try await withCheckedThrowingContinuation { continuation in
            client.fetchTracking(orderNumber: order.rawValue) { info, error in
                if let info {
                    continuation.resume(returning: info)
                } else {
                    continuation.resume(throwing: error ?? TrackingError.unknown)   // neither: still resume exactly once
                }
            }
        }
        return DeliveryStatus(info)
    }
}

extension DeliveryStatus {
    nonisolated init(_ info: LegacyTrackingInfo) {
        switch info.stateCode {
        case 1: self = .picking
        case 2: self = .outForDelivery(eta: info.estimatedArrival)
        case 3: self = .delivered
        default: self = .unknown
        }
    }
}
#endif
