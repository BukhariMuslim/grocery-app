import SwiftUI
import CoreModels
import DesignSystem
import SearchFeature
import ProductDetailFeature
import CartFeature
import CheckoutFeature
import OrderHistoryFeature

/// The whole app: sign-in, then the tabs. The app target only creates this with `AppComposer.live()`.
public struct RootView: View {
    let composer: AppComposer

    public init(composer: AppComposer) {
        self.composer = composer
    }

    public var body: some View {
        Group {
            if let scope = composer.userScope {
                SignedInView(composer: composer, router: composer.router, scope: scope)
            } else {
                SignInView(signIn: { composer.signIn(.demo) })
            }
        }
        .onOpenURL { composer.router.open($0) }
    }
}

private struct SignedInView: View {
    let composer: AppComposer
    @Bindable var router: Router
    let scope: UserScope
    @State private var search: SearchModel?
    @State private var showingAccount = false

    var body: some View {
        TabView(selection: $router.tab) {
            NavigationStack(path: $router.shopPath) {
                Group {
                    if let search { SearchView(model: search) }
                }
                .navigationDestination(for: Route.self) { destination($0) }
            }
            .tabItem { Label(String(localized: "Shop", bundle: .module), systemImage: "basket") }
            .tag(Router.Tab.shop)

            NavigationStack(path: $router.ordersPath) {
                OrdersScreen(composer: composer)
                    .toolbar {
                        Button { showingAccount = true } label: { Image(systemName: "person.crop.circle") }
                            .accessibilityLabel(Text("Account", bundle: .module))
                            .accessibilityIdentifier("account.open")
                    }
                    .navigationDestination(for: Route.self) { destination($0) }
            }
            .tabItem { Label(String(localized: "Orders", bundle: .module), systemImage: "list.bullet.rectangle") }
            .tag(Router.Tab.orders)

            NavigationStack(path: $router.cartPath) {
                CartView(model: scope.cart, checkout: { router.show(.checkout) })
                    .navigationDestination(for: Route.self) { destination($0) }
            }
            .tabItem { Label(String(localized: "Cart", bundle: .module), systemImage: "cart") }
            .badge(scope.cart.itemCount)
            .tag(Router.Tab.cart)
        }
        .onAppear {
            if search == nil { search = composer.makeSearchModel() }
        }
        .sheet(isPresented: $showingAccount) {
            AccountView(name: scope.user.name, signOut: {
                showingAccount = false
                composer.signOut()
            })
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .product(let id):
            if let model = composer.makeProductDetailModel(id: id) {
                ModelHost(model: model) { ProductDetailView(model: $0) }
            }
        case .checkout:
            if let model = composer.makeCheckoutModel() {
                ModelHost(model: model) { CheckoutView(model: $0) }
            }
        case .orderConfirmation(let id):
            OrderConfirmationView(orderID: id, makeTracker: composer.makeDeliveryTrackerModel,
                                  continueShopping: { router.continueShopping() })
        case .cart, .orders:
            EmptyView()     // tabs, not pushed screens
        }
    }
}

private struct OrdersScreen: View {
    let composer: AppComposer
    @State private var model: OrderHistoryModel?
    @State private var deliveryUpdates: DeliveryUpdatesModel?

    var body: some View {
        Group {
            if let model { OrderHistoryView(model: model, deliveryUpdates: deliveryUpdates) } else { ProgressView() }
        }
        .onAppear {
            if model == nil {
                model = composer.makeOrderHistoryModel()
                deliveryUpdates = composer.makeDeliveryUpdatesModel()
            }
        }
    }
}

private struct OrderConfirmationView: View {
    let orderID: OrderID
    let makeTracker: () -> DeliveryTrackerModel?
    let continueShopping: () -> Void
    @State private var tracker: DeliveryTrackerModel?

    var body: some View {
        ContentUnavailableView {
            Label(String(localized: "Order placed", bundle: .module), systemImage: "checkmark.circle")
        } description: {
            Text("Order \(orderID.rawValue) is on its way to being picked.", bundle: .module)
            if let status = tracker?.statusText {
                Text(status).accessibilityIdentifier("order.liveStatus")
            }
        } actions: {
            Button(String(localized: "Continue shopping", bundle: .module), action: continueShopping)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("order.continueShopping")
        }
        .navigationBarBackButtonHidden()
        .task {
            // Leaving the screen cancels this task, which stops the tracking.
            if tracker == nil { tracker = makeTracker() }
            await tracker?.track(order: orderID)
        }
    }
}

private struct SignInView: View {
    let signIn: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "basket.fill").font(.system(size: 64)).foregroundStyle(.tint)
            Text("Fresh groceries, delivered.", bundle: .module).font(.title2.bold()).multilineTextAlignment(.center)
            Spacer()
            Button(action: signIn) {
                Text("Sign in as demo customer", bundle: .module).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("signIn.demo")
        }
        .padding()
    }
}

private struct AccountView: View {
    let name: String
    let signOut: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Text("Signed in as \(name)", bundle: .module)
                Button(String(localized: "Sign out", bundle: .module), role: .destructive, action: signOut)
                    .accessibilityIdentifier("account.signOut")
            }
            .navigationTitle(Text("Account", bundle: .module))
            .toolbar { Button(String(localized: "Done", bundle: .module)) { dismiss() } }
        }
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
