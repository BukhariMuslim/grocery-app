import Foundation
import Testing
import UserNotifications
import CoreModels
import SearchFeature
import CartFeature
import OrderHistoryFeature

@MainActor
@Suite("Memory leaks")
struct MemoryLeakTests {
    @Test("SearchModel and its search are released after a search")
    func searchModel() async {
        weak var weakSUT: SearchModel?
        weak var weakSearch: ProductSearchSpy?

        do {
            let search = ProductSearchSpy(pages: [.sample(count: 3)])
            let sut = SearchModel(search: search, actions: .init(selectProduct: { _ in }), sleep: { _ in })
            weakSUT = sut
            weakSearch = search
            await sut.search("milk")
        }

        #expect(weakSUT == nil, "SearchModel should be deallocated. Potential retain cycle.")
        #expect(weakSearch == nil, "ProductSearchSpy should be deallocated. Potential retain cycle.")
    }

    @Test("CartModel is released after changes are saved")
    func cartModel() async throws {
        weak var weakSUT: CartModel?

        do {
            let sut = CartModel(store: InMemoryCartStore())
            weakSUT = sut
            try await sut.add(.milk(stock: 10), quantity: 2)
            await sut.decrement("milk")
        }

        #expect(weakSUT == nil, "CartModel should be deallocated. Potential retain cycle.")
    }
}

@MainActor
@Suite("Delivery updates permission")
struct DeliveryUpdatesTests {
    @Test("Prompt follows the notification permission", arguments: [
        (UNAuthorizationStatus.notDetermined, DeliveryUpdatesModel.Prompt.askPermission),
        (.denied, .openSettings),
        (.authorized, .none),
        (.provisional, .none),
    ])
    func prompt(status: UNAuthorizationStatus, expected: DeliveryUpdatesModel.Prompt) async {
        let sut = DeliveryUpdatesModel(permission: NotificationPermissionStub(current: status))
        await sut.onAppear()
        #expect(sut.prompt == expected)
    }

    @Test("Asking for permission re-checks the status afterwards")
    func requestThenRecheck() async {
        let permission = NotificationPermissionStub(current: .notDetermined, afterRequest: .authorized)
        let sut = DeliveryUpdatesModel(permission: permission)
        await sut.onAppear()
        await sut.turnOnTapped()
        #expect(sut.prompt == .none)
    }
}

final class NotificationPermissionStub: NotificationPermission, @unchecked Sendable {
    private var current: UNAuthorizationStatus
    private let afterRequest: UNAuthorizationStatus?

    init(current: UNAuthorizationStatus, afterRequest: UNAuthorizationStatus? = nil) {
        self.current = current
        self.afterRequest = afterRequest
    }

    func status() async -> UNAuthorizationStatus { current }

    func request() async throws -> Bool {
        if let afterRequest { current = afterRequest }
        return current == .authorized
    }
}

@MainActor
@Suite("Live delivery tracking")
struct DeliveryTrackerTests {
    private let ireland = Locale(identifier: "en_IE")

    @Test("Shows each status and stops once the order is delivered")
    func followsUntilDelivered() async {
        let tracking = DeliveryTrackingStub([.picking, .outForDelivery(eta: nil), .delivered])
        let sut = DeliveryTrackerModel(tracking: tracking, locale: ireland, interval: .zero)

        await sut.track(order: "A-1001")     // returns only because the stream ended

        #expect(sut.statusText == "Delivered")
        #expect(await tracking.checks == 3)
    }

    @Test("Leaving the screen stops tracking and releases the model")
    func cancelStopsAndReleases() async {
        let tracking = DeliveryTrackingStub(repeating: .picking)
        weak var weakSUT: DeliveryTrackerModel?

        do {
            let sut = DeliveryTrackerModel(tracking: tracking, locale: ireland, interval: .milliseconds(5))
            weakSUT = sut
            let screenTask = Task { await sut.track(order: "A-1001") }   // what .task does for the screen
            while await tracking.checks < 2 { await Task.yield() }
            screenTask.cancel()
            await screenTask.value
        }
        try? await Task.sleep(for: .milliseconds(20))      // a check already running when the screen closed may finish
        let checksAfterLeaving = await tracking.checks
        try? await Task.sleep(for: .milliseconds(50))      // ten polling intervals: none should happen

        #expect(weakSUT == nil, "DeliveryTrackerModel should be deallocated. Potential retain cycle.")
        #expect(await tracking.checks == checksAfterLeaving, "Polling should stop when the screen goes away.")
    }
}

/// Returns the given statuses in order, then keeps returning the last one.
actor DeliveryTrackingStub: DeliveryTracking {
    private var statuses: [DeliveryStatus]
    private(set) var checks = 0

    init(_ statuses: [DeliveryStatus]) { self.statuses = statuses }
    init(repeating status: DeliveryStatus) { self.statuses = [status] }

    func status(of order: OrderID) async throws -> DeliveryStatus {
        checks += 1
        return statuses.count > 1 ? statuses.removeFirst() : statuses[0]
    }
}
