import SwiftUI
import Observation
import CoreModels
import DesignSystem

public struct CartLineViewData: Equatable, Identifiable, Sendable {
    public let id: ProductID
    public let name: String
    public let quantity: Int
    public let quantityText: String
    public let price: String

    public init(id: ProductID, name: String, quantity: Int, quantityText: String, price: String) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.quantityText = quantityText
        self.price = price
    }
}

/// The customer's cart. Loads from and saves to a `CartStore`; product screens add to it through `CartAdding`.
@MainActor
@Observable
public final class CartModel: CartAdding {
    public private(set) var cart = Cart()
    public private(set) var isLoaded = false
    public private(set) var recommended: [Product] = []
    private let store: CartStore
    private let recommendations: RecommendationLoading
    private let locale: Locale
    private let now: @Sendable () -> Date

    /// `recommendations` is a null object (`NoRecommendations`) when the feature is off, so the cart never checks.
    public init(store: CartStore, recommendations: RecommendationLoading = NoRecommendations(),
                locale: Locale = .current, now: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.recommendations = recommendations
        self.locale = locale
        self.now = now
    }

    public func recommendedPrice(_ product: Product) -> String {
        product.price.formatted(locale: locale)
    }

    public func loadRecommendations() async {
        recommended = cart.isEmpty ? [] : ((try? await recommendations.recommendations(for: cart)) ?? [])
    }

    public var lines: [CartLineViewData] {
        cart.lines.map {
            CartLineViewData(id: $0.productID, name: $0.name, quantity: $0.quantity,
                             quantityText: String(localized: "Quantity \($0.quantity)", bundle: .module),
                             price: $0.subtotal.formatted(locale: locale))
        }
    }

    public var itemCount: Int { cart.itemCount }
    public var total: String { cart.total.formatted(locale: locale) }
    public var lineTitles: [String] { cart.lines.map(\.name) }

    public func onAppear() async {
        guard !isLoaded else { return }
        cart = (try? await store.load()) ?? Cart()
        isLoaded = true
    }

    public func add(_ product: Product, quantity: Int) async throws {
        await onAppear()
        try cart.add(product, quantity: quantity)
        await persist()
        recommended.removeAll { $0.id == product.id }
    }

    public func increment(_ id: ProductID) async {
        try? cart.setQuantity(cart.quantity(of: id) + 1, of: id)
        await persist()
    }

    public func decrement(_ id: ProductID) async {
        try? cart.setQuantity(max(0, cart.quantity(of: id) - 1), of: id)
        await persist()
    }

    public func remove(_ id: ProductID) async {
        cart.remove(id)
        await persist()
    }

    /// Replaces the whole cart, for example after a reorder.
    public func replace(with newCart: Cart) async {
        cart = newCart
        await persist()
    }

    public func clear() async {
        cart.removeAll()
        try? await store.delete()
    }

    private func persist() async {
        cart.updatedAt = now()
        try? await store.save(cart)
    }
}

public struct CartView: View {
    private let model: CartModel
    private let checkout: () -> Void

    public init(model: CartModel, checkout: @escaping () -> Void) {
        self.model = model
        self.checkout = checkout
    }

    public var body: some View {
        Group {
            if model.cart.isEmpty {
                ContentUnavailableView(String(localized: "Your cart is empty", bundle: .module), systemImage: "cart")
            } else {
                List {
                    ForEach(model.lines) { line in
                        CartLineRow(data: line,
                                    increment: { Task { await model.increment(line.id) } },
                                    decrement: { Task { await model.decrement(line.id) } })
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { model.lines[$0].id }
                        Task { for id in ids { await model.remove(id) } }
                    }
                    if !model.recommended.isEmpty {
                        Section(String(localized: "You might also like", bundle: .module)) {
                            ForEach(model.recommended) { product in
                                HStack {
                                    Text(product.name)
                                    Spacer()
                                    Text(model.recommendedPrice(product)).monospacedDigit()
                                    Button { Task { try? await model.add(product, quantity: 1) } } label: {
                                        Image(systemName: "plus.circle.fill")
                                    }
                                    .buttonStyle(.borderless)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .accessibilityLabel(Text("Add \(product.name)", bundle: .module))
                                    .accessibilityIdentifier("cart.recommended.\(product.id.rawValue)")
                                }
                            }
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 8) {
                        HStack {
                            Text("Total", bundle: .module).font(.headline)
                            Spacer()
                            Text(model.total).font(.headline.monospacedDigit()).accessibilityIdentifier("cart.total")
                        }
                        Button(action: checkout) {
                            Text("Checkout", bundle: .module).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("cart.checkout")
                    }
                    .padding()
                    .background(.bar)
                }
            }
        }
        .navigationTitle(Text("Cart", bundle: .module))
        .task {
            await model.onAppear()
            await model.loadRecommendations()
        }
    }
}

/// One cart line with its quantity stepper.
public struct CartLineRow: View {
    let data: CartLineViewData
    let increment: () -> Void
    let decrement: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(data: CartLineViewData, increment: @escaping () -> Void, decrement: @escaping () -> Void) {
        self.data = data
        self.increment = increment
        self.decrement = decrement
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())

        layout {
            VStack(alignment: .leading) {
                Text(data.name).font(.body)
                Text(data.quantityText).font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            HStack(spacing: 4) {
                Button(action: decrement) { Image(systemName: "minus") }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(Text("Decrease quantity of \(data.name)", bundle: .module))
                Button(action: increment) { Image(systemName: "plus") }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(Text("Increase quantity of \(data.name)", bundle: .module))
            }
            .buttonStyle(.borderless)
            Text(data.price).font(.body.monospacedDigit())
        }
    }
}
