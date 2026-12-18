import SwiftUI
import Observation
import CoreModels
import Checkout
import DesignSystem

public struct OrderRowViewData: Equatable, Identifiable, Sendable {
    public let id: OrderID
    public let title: String
    public let placed: String
    public let total: String
    public let status: String
    public let itemCount: String

    public init(_ order: Order, locale: Locale, now: Date, live: DeliveryStatus? = nil) {
        id = order.id
        title = String(localized: "Order \(order.id.rawValue)", bundle: .module)
        let relative = RelativeDateTimeFormatter()
        relative.locale = locale
        relative.dateTimeStyle = .named
        relative.formattingContext = .beginningOfSentence
        placed = relative.localizedString(for: order.placedAt, relativeTo: now)
        total = order.total.formatted(locale: locale)
        let count = order.lines.reduce(0) { $0 + $1.quantity }
        itemCount = String(localized: "\(count) items", bundle: .module)
        if let live {
            status = Self.text(for: live, locale: locale)
            return
        }
        status = switch order.status {
        case .placed: String(localized: "Placed", bundle: .module)
        case .picking: String(localized: "Being picked", bundle: .module)
        case .outForDelivery: String(localized: "Out for delivery", bundle: .module)
        case .delivered: String(localized: "Delivered", bundle: .module)
        case .cancelled: String(localized: "Cancelled", bundle: .module)
        case .unknown: String(localized: "Updated", bundle: .module)
        }
    }
}

extension OrderRowViewData {
    static func text(for status: DeliveryStatus, locale: Locale) -> String {
        switch status {
        case .picking: String(localized: "Being picked", bundle: .module)
        case .outForDelivery(let eta?):
            String(localized: "Arriving \(eta.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)))", bundle: .module)
        case .outForDelivery(nil): String(localized: "Out for delivery", bundle: .module)
        case .delivered: String(localized: "Delivered", bundle: .module)
        case .unknown: String(localized: "Updated", bundle: .module)
        }
    }
}

/// Order history: pages with a cursor, falls back to orders saved on the device when offline.
@MainActor
@Observable
public final class OrderHistoryModel {
    public private(set) var state: LoadState<[OrderRowViewData]> = .loading
    public private(set) var isShowingSavedOrders = false
    public private(set) var reorderMessage: String?
    private var orders: [Order] = []
    private var nextCursor: String?
    private var isLoadingNextPage = false

    private var liveStatus: [OrderID: DeliveryStatus] = [:]
    private let loader: OrderHistoryLoading
    private let tracking: DeliveryTracking?
    private let store: OrderStore?
    private let reorder: @MainActor (Order) async throws -> ReorderResult
    private let locale: Locale
    private let now: @Sendable () -> Date

    public init(loader: OrderHistoryLoading, store: OrderStore?, tracking: DeliveryTracking? = nil, locale: Locale = .current,
                now: @escaping @Sendable () -> Date = Date.init,
                reorder: @escaping @MainActor (Order) async throws -> ReorderResult) {
        self.loader = loader
        self.tracking = tracking
        self.store = store
        self.locale = locale
        self.now = now
        self.reorder = reorder
    }

    /// Shows the orders saved on the device at once, then replaces them with the server's.
    public func load() async {
        if orders.isEmpty, let saved = try? await store?.recentOrders(limit: 20), !saved.isEmpty {
            orders = saved.map { Order(id: $0.id, placedAt: $0.placedAt, lines: [], deliveryFee: $0.total, status: $0.status) }
            publish()
        }
        do {
            let page = try await loader.orders(cursor: nil)
            orders = page.orders
            nextCursor = page.nextCursor
            isShowingSavedOrders = false
            publish()
            try? await store?.save(page.orders.map(OrderSummary.init))
            await refreshLiveStatus()
        } catch LoadError.cancelled {
        } catch {
            if orders.isEmpty {
                state = .failed(message: String(localized: "Couldn't load your orders.", bundle: .module))
            } else {
                isShowingSavedOrders = true   // keep what's shown; say it may be out of date
            }
        }
    }

    /// Asks the tracking service about orders still on their way, all at once.
    public func refreshLiveStatus() async {
        guard let tracking else { return }
        let active = orders.filter { [.placed, .picking, .outForDelivery].contains($0.status) }.map(\.id)
        guard !active.isEmpty else { return }
        let statuses = await withTaskGroup(of: (OrderID, DeliveryStatus?).self) { group in
            for id in active {
                group.addTask { (id, try? await tracking.status(of: id)) }
            }
            var result: [OrderID: DeliveryStatus] = [:]
            for await (id, status) in group {
                if let status { result[id] = status }
            }
            return result
        }
        liveStatus.merge(statuses) { $1 }
        publish()
    }

    public func rowAppeared(_ id: OrderID) {
        guard let index = orders.firstIndex(where: { $0.id == id }), index >= orders.count - 5 else { return }
        Task { await loadNextPage() }
    }

    public func loadNextPage() async {
        guard let cursor = nextCursor, !isLoadingNextPage else { return }
        isLoadingNextPage = true
        defer { isLoadingNextPage = false }
        guard let page = try? await loader.orders(cursor: cursor) else { return }
        orders += page.orders
        nextCursor = page.nextCursor
        publish()
    }

    public func order(_ id: OrderID) -> Order? {
        orders.first { $0.id == id }
    }

    public func reorderTapped(_ id: OrderID) async {
        guard let order = order(id), !order.lines.isEmpty else { return }
        do {
            let result = try await reorder(order)
            let added = result.cart.itemCount
            reorderMessage = result.skipped.isEmpty
                ? String(localized: "Added to your cart. \(added) items in your cart.", bundle: .module)
                : String(localized: "Added to your cart. Not available: \(result.skipped.formatted(.list(type: .and))).", bundle: .module)
        } catch {
            reorderMessage = String(localized: "Couldn't reorder. Try again in a moment.", bundle: .module)
        }
    }

    private func publish() {
        state = orders.isEmpty ? .empty : .loaded(orders.map { OrderRowViewData($0, locale: locale, now: now(), live: liveStatus[$0.id]) })
    }
}

public struct OrderHistoryView: View {
    private let model: OrderHistoryModel
    private let deliveryUpdates: DeliveryUpdatesModel?

    public init(model: OrderHistoryModel, deliveryUpdates: DeliveryUpdatesModel? = nil) {
        self.model = model
        self.deliveryUpdates = deliveryUpdates
    }

    public var body: some View {
        LoadStateView(state: model.state, emptyTitle: LocalizedStringResource("No orders yet", bundle: .atURL(Bundle.module.bundleURL)),
                      retry: { Task { await model.load() } }) { rows in
            List {
                if let deliveryUpdates {
                    DeliveryUpdatesBanner(model: deliveryUpdates)
                }
                if model.isShowingSavedOrders {
                    Text("You're offline. Showing saved orders.", bundle: .module).font(.footnote).foregroundStyle(.secondary)
                }
                if let message = model.reorderMessage {
                    Text(message).font(.footnote).accessibilityIdentifier("orders.reorderMessage")
                }
                ForEach(rows) { row in
                    OrderRow(data: row, canReorder: !(model.order(row.id)?.lines.isEmpty ?? true)) {
                        Task { await model.reorderTapped(row.id) }
                    }
                    .onAppear { model.rowAppeared(row.id) }
                }
            }
        }
        .navigationTitle(Text("Orders", bundle: .module))
        .task {
            // Independent work, so it runs at the same time: the permission check doesn't wait for the orders.
            async let permissionChecked: Void? = deliveryUpdates?.onAppear()
            await model.load()
            _ = await permissionChecked
        }
        .refreshable { await model.load() }
    }
}

struct OrderRow: View {
    let data: OrderRowViewData
    let canReorder: Bool
    let reorder: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(data.title).font(.headline)
                Text(verbatim: "\(data.placed) · \(data.itemCount)").font(.subheadline).foregroundStyle(.secondary)
                Text(data.status).font(.caption)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            VStack(alignment: .trailing) {
                Text(data.total).monospacedDigit()
                if canReorder {
                    Button(String(localized: "Reorder", bundle: .module), action: reorder)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("order.reorder.\(data.id.rawValue)")
                }
            }
        }
    }
}
