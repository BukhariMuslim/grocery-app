import SwiftUI
import CoreModels
import DesignSystem
import SearchFeature
import ProductDetailFeature
import CartFeature
import CheckoutFeature
import OrderHistoryFeature

/// The whole app: three tabs. The app target only creates this with `AppComposer.live()`.
public struct RootView: View {
    let composer: AppComposer
    @State private var tab = Tab.shop

    enum Tab: Hashable { case shop, orders, cart }

    public init(composer: AppComposer) {
        self.composer = composer
    }

    public var body: some View {
        TabView(selection: $tab) {
            ShopTab(composer: composer)
                .tabItem { Label(String(localized: "Shop", bundle: .module), systemImage: "basket") }
                .tag(Tab.shop)
            OrdersTab(composer: composer)
                .tabItem { Label(String(localized: "Orders", bundle: .module), systemImage: "list.bullet.rectangle") }
                .tag(Tab.orders)
            CartTab(composer: composer, continueShopping: { tab = .shop })
                .tabItem { Label(String(localized: "Cart", bundle: .module), systemImage: "cart") }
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
            Group {
                if let search { SearchView(model: search) } else { ProgressView() }
            }
            .navigationDestination(item: $selected) { id in
                ModelHost(model: composer.makeProductDetailModel(id: id)) { ProductDetailView(model: $0) }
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
            Group {
                if let model { OrderHistoryView(model: model, deliveryUpdates: deliveryUpdates) } else { ProgressView() }
            }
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
    let continueShopping: () -> Void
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
                        // After an order, back must not return to checkout: the stack becomes just the confirmation.
                        ModelHost(model: composer.makeCheckoutModel(onPlaced: { order in path = [.confirmation(order.id)] })) {
                            CheckoutView(model: $0)
                        }
                    case .confirmation(let id):
                        OrderConfirmationView(orderID: id, continueShopping: {
                            path = []
                            continueShopping()
                        })
                    }
                }
        }
    }
}

private struct OrderConfirmationView: View {
    let orderID: OrderID
    let continueShopping: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(String(localized: "Order placed", bundle: .module), systemImage: "checkmark.circle")
        } description: {
            Text("Order \(orderID.rawValue) is on its way to being picked.", bundle: .module)
        } actions: {
            Button(String(localized: "Continue shopping", bundle: .module), action: continueShopping)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("order.continueShopping")
        }
        .navigationBarBackButtonHidden()
    }
}

/// Keeps a screen's model for the screen's lifetime, however often the parent re-renders.
private struct ModelHost<Model: AnyObject, Content: View>: View {
    @State private var model: Model
    private let content: (Model) -> Content

    init(model: @autoclosure () -> Model, @ViewBuilder content: @escaping (Model) -> Content) {
        _model = State(initialValue: model())
        self.content = content
    }

    var body: some View { content(model) }
}
