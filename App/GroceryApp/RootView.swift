import SwiftUI
import CoreModels
import DesignSystem
import SearchFeature
import ProductDetailFeature
import CartFeature
import CheckoutFeature
import OrderHistoryFeature

struct RootView: View {
    let composer: AppComposer
    @State private var tab = Tab.shop

    enum Tab: Hashable { case shop, orders, cart }

    var body: some View {
        TabView(selection: $tab) {
            ShopTab(composer: composer)
                .tabItem { Label("Shop", systemImage: "basket") }
                .tag(Tab.shop)
            OrdersTab(composer: composer)
                .tabItem { Label("Orders", systemImage: "list.bullet.rectangle") }
                .tag(Tab.orders)
            CartTab(composer: composer)
                .tabItem { Label("Cart", systemImage: "cart") }
                .badge(composer.cart.itemCount)
                .tag(Tab.cart)
        }
    }
}

private struct ShopTab: View {
    let composer: AppComposer
    @State private var selected: ProductID?
    @State private var search: SearchModel?

    var body: some View {
        NavigationStack {
            if let search {
                SearchView(model: search)
                    .navigationDestination(item: $selected) { id in
                        ModelHost(make: { composer.makeProductDetailModel(id: id) }) { ProductDetailView(model: $0) }
                    }
            }
        }
        .onAppear {
            if search == nil { search = composer.makeSearchModel(onSelect: { selected = $0 }) }
        }
    }
}

private struct OrdersTab: View {
    let composer: AppComposer
    @State private var model: OrderHistoryModel?
    @State private var deliveryUpdates: DeliveryUpdatesModel?

    var body: some View {
        NavigationStack {
            if let model { OrderHistoryView(model: model, deliveryUpdates: deliveryUpdates) }
        }
        .onAppear {
            if model == nil {
                model = composer.makeOrderHistoryModel()
                deliveryUpdates = composer.makeDeliveryUpdatesModel()
            }
        }
    }
}

private struct CartTab: View {
    let composer: AppComposer
    @State private var path: [CartRoute] = []

    enum CartRoute: Hashable {
        case checkout
        case confirmation(OrderID)
    }

    var body: some View {
        NavigationStack(path: $path) {
            CartView(model: composer.cart, checkout: { path.append(.checkout) })
                .navigationDestination(for: CartRoute.self) { route in
                    switch route {
                    case .checkout:
                        ModelHost(make: { composer.makeCheckoutModel(onPlaced: { order in path = [.confirmation(order.id)] }) }) {
                            CheckoutView(model: $0)
                        }
                    case .confirmation(let id):
                        OrderConfirmationView(orderID: id)
                    }
                }
        }
    }
}

private struct OrderConfirmationView: View {
    let orderID: OrderID

    var body: some View {
        ContentUnavailableView {
            Label("Order placed", systemImage: "checkmark.circle")
        } description: {
            Text("Order \(orderID.rawValue) is on its way to being picked.")
        }
        .accessibilityIdentifier("order.confirmation")
        .navigationBarBackButtonHidden()
    }
}

/// Creates a screen's model once and keeps it for the screen's lifetime, however often the parent re-renders.
private struct ModelHost<Model: AnyObject, Content: View>: View {
    @State private var model: Model
    private let content: (Model) -> Content

    init(make: () -> Model, @ViewBuilder content: @escaping (Model) -> Content) {
        _model = State(initialValue: make())
        self.content = content
    }

    var body: some View { content(model) }
}
