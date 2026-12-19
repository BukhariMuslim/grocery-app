import Foundation
import Observation
import CoreModels

/// Follows one order's delivery status while its screen is showing.
@MainActor
@Observable
public final class DeliveryTrackerModel {
    public private(set) var statusText: String?
    private let tracking: DeliveryTracking
    private let locale: Locale
    private let interval: Duration

    public init(tracking: DeliveryTracking, locale: Locale = .current, interval: Duration = .seconds(30)) {
        self.tracking = tracking
        self.locale = locale
        self.interval = interval
    }

    /// Runs until the order is delivered or the calling task is cancelled. Call it from the screen's `.task`,
    /// so leaving the screen cancels it; nothing here keeps the model alive after that.
    public func track(order: OrderID) async {
        for await status in tracking.updates(for: order, every: interval) {
            statusText = OrderRowViewData.text(for: status, locale: locale)
        }
    }
}
