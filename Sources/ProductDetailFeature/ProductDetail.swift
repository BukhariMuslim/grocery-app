import SwiftUI
import Observation
import CoreModels
import DesignSystem

/// What the product screen shows, ready to display.
public struct ProductDetailViewData: Equatable, Sendable {
    public let name: String
    public let price: String
    public let wasPrice: String?
    public let stockText: String
    public let isInStock: Bool
    public let imageURL: URL?

    public init(_ product: Product, locale: Locale) {
        name = product.name
        price = product.price.formatted(locale: locale)
        wasPrice = product.wasPrice?.formatted(locale: locale)
        isInStock = product.isInStock
        imageURL = product.imageURL
        stockText = switch product.stock {
        case 0: String(localized: "Sold out", bundle: .module)
        case 1...3: String(localized: "Only \(product.stock) left", bundle: .module)
        default: String(localized: "In stock", bundle: .module)
        }
    }
}

@MainActor
@Observable
public final class ProductDetailModel {
    public enum State: Equatable {
        case loading
        case loaded(ProductDetailViewData)
        case failed(message: String)
    }

    public private(set) var state: State = .loading
    public private(set) var isAddingToCart = false
    public private(set) var addedCount = 0
    public private(set) var addError: String?

    private let id: ProductID
    private let loader: ProductLoader
    private let cart: CartAdding
    private let locale: Locale
    private var product: Product?

    public init(id: ProductID, loader: ProductLoader, cart: CartAdding, locale: Locale = .current) {
        self.id = id
        self.loader = loader
        self.cart = cart
        self.locale = locale
    }

    public var canAddToCart: Bool {
        guard case .loaded(let data) = state else { return false }
        return data.isInStock && !isAddingToCart
    }

    public func onAppear() async {
        do {
            let product = try await loader.load(id)
            self.product = product
            state = .loaded(ProductDetailViewData(product, locale: locale))
        } catch LoadError.cancelled {
        } catch {
            state = .failed(message: String(localized: "Couldn't load this product.", bundle: .module))
        }
    }

    public func addToCart() async {
        guard let product, canAddToCart else { return }
        isAddingToCart = true
        defer { isAddingToCart = false }
        do {
            try await cart.add(product, quantity: 1)
            addedCount += 1
            addError = nil
        } catch CartError.quantityLimitReached {
            addError = String(localized: "You can add up to 20 of one product.", bundle: .module)
        } catch {
            addError = String(localized: "Couldn't add to your cart.", bundle: .module)
        }
    }
}

public struct ProductDetailView: View {
    private let model: ProductDetailModel

    public init(model: ProductDetailModel) {
        self.model = model
    }

    public var body: some View {
        Group {
            switch model.state {
            case .loading:
                ProgressView()
            case .loaded(let data):
                ProductDetailContent(data: data, addedCount: model.addedCount, addError: model.addError)
            case .failed(let message):
                ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { Task { await model.addToCart() } } label: {
                Text("Add to cart", bundle: .module).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!model.canAddToCart)
            .padding()
            .accessibilityIdentifier("product.addToCart")
        }
        .task { await model.onAppear() }
    }
}

struct ProductDetailContent: View {
    let data: ProductDetailViewData
    let addedCount: Int
    let addError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ProductImage(url: data.imageURL, size: 280).frame(maxWidth: .infinity)
                Text(data.name).font(.title2.bold())
                PriceLabel(price: data.price, wasPrice: data.wasPrice)
                Text(data.stockText).foregroundStyle(data.isInStock ? Color.secondary : Color.red)
                if addedCount > 0 {
                    Label(String(localized: "Added to cart", bundle: .module), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("product.added")
                }
                if let addError {
                    Text(addError).foregroundStyle(.red)
                }
            }
            .padding()
        }
    }
}
