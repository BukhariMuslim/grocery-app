import SwiftUI
import CoreModels
import DesignSystem

/// What one search result row shows, ready to display. Mapped once, when a page arrives.
public struct ProductRowViewData: Equatable, Identifiable, Sendable {
    public let id: ProductID
    public let name: String
    public let price: String
    public let wasPrice: String?
    public let badge: Badge?
    public let thumbnailURL: URL?

    public enum Badge: Equatable, Sendable {
        case soldOut
        case lowStock(count: Int)
        case offer
    }

    public init(id: ProductID, name: String, price: String, wasPrice: String?, badge: Badge?, thumbnailURL: URL?) {
        self.id = id
        self.name = name
        self.price = price
        self.wasPrice = wasPrice
        self.badge = badge
        self.thumbnailURL = thumbnailURL
    }

    public init(_ product: Product, locale: Locale) {
        id = product.id
        name = product.name
        price = product.price.formatted(locale: locale)
        wasPrice = product.wasPrice?.formatted(locale: locale)
        thumbnailURL = product.imageURL
        badge = switch product.stock {
        case 0: .soldOut
        case 1...3: .lowStock(count: product.stock)
        default: product.wasPrice == nil ? nil : .offer
        }
    }
}

/// One product in a list: image, name, price and badge. Fits the largest text sizes.
public struct ProductRow: View {
    let data: ProductRowViewData
    @ScaledMetric(relativeTo: .body) private var imageSize: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(data: ProductRowViewData) {
        self.data = data
    }

    /// The image's size in points. At accessibility sizes the image sits above the text, capped so it doesn't fill the row.
    public static func imageSize(_ scaled: CGFloat, typeSize: DynamicTypeSize) -> CGFloat {
        typeSize.isAccessibilitySize ? min(scaled, 96) : scaled
    }

    public var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // At accessibility sizes a row is too narrow for image, name and price side by side.
                VStack(alignment: .leading, spacing: 8) {
                    ProductImage(url: data.thumbnailURL, size: Self.imageSize(imageSize, typeSize: typeSize))
                    Text(data.name).font(.body)
                    if let badge = data.badge { badgeView(badge) }
                    PriceLabel(price: data.price, wasPrice: data.wasPrice)
                }
            } else {
                HStack(spacing: 12) {
                    ProductImage(url: data.thumbnailURL, size: Self.imageSize(imageSize, typeSize: typeSize))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(data.name).font(.body)
                        if let badge = data.badge { badgeView(badge) }
                    }
                    Spacer()
                    PriceLabel(price: data.price, wasPrice: data.wasPrice)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func badgeView(_ badge: ProductRowViewData.Badge) -> some View {
        switch badge {
        case .soldOut: BadgeView(String(localized: "Sold out", bundle: .module), style: .warning)
        case .lowStock(let count): BadgeView(String(localized: "Only \(count) left", bundle: .module), style: .warning)
        case .offer: BadgeView(String(localized: "Offer", bundle: .module), style: .offer)
        }
    }
}

extension ProductRowViewData {
    static let milk = ProductRowViewData(id: "milk", name: "Whole Milk 1L", price: "€1.19", wasPrice: nil, badge: nil, thumbnailURL: nil)
    static let longNameOffer = ProductRowViewData(id: "eggs", name: "Organic free-range large brown eggs, pack of 12",
                                                  price: "€4.49", wasPrice: "€5.29", badge: .lowStock(count: 2), thumbnailURL: nil)
    static let soldOut = ProductRowViewData(id: "bread", name: "Sourdough Bread", price: "€3.20", wasPrice: nil, badge: .soldOut, thumbnailURL: nil)
}

#Preview("Row states", traits: .sizeThatFitsLayout) {
    VStack(spacing: 0) {
        ProductRow(data: .milk)
        ProductRow(data: .longNameOffer)
        ProductRow(data: .soldOut)
    }
    .padding()
}

#Preview("Largest text, dark", traits: .sizeThatFitsLayout) {
    ProductRow(data: .longNameOffer)
        .padding()
        .environment(\.dynamicTypeSize, .accessibility3)
        .preferredColorScheme(.dark)
}

#Preview("Dutch", traits: .sizeThatFitsLayout) {
    ProductRow(data: .longNameOffer)
        .padding()
        .environment(\.locale, Locale(identifier: "nl_NL"))
}
