import Foundation
import Testing
import UserNotifications
import CoreModels
@testable import SearchFeature
@testable import CartFeature
@testable import OrderHistoryFeature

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
            sut.queryChanged("milk")
            await sut.searchTaskForTesting?.value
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
