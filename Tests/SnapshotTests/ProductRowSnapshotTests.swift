#if canImport(UIKit)
import SwiftUI
import Testing
import SnapshotTesting
import SearchFeature
import CartFeature

/// Snapshot tests render one view state at a time, with a fixed model, on a fixed device size.
/// Record references on one simulator and OS version, and run on the same in CI.
/// The first run records missing references and fails; commit them, then run again.
@MainActor
@Suite("Snapshots", .snapshots(record: .missing))
struct ProductRowSnapshotTests {
    @Test("Product rows: in stock, offer with a long name, sold out; light and dark")
    func productRows() {
        let rows = VStack(spacing: 0) {
            ProductRow(data: .milk)
            ProductRow(data: .longNameOffer)
            ProductRow(data: .soldOut)
        }
        .padding()
        .frame(width: 390)

        let host = UIHostingController(rootView: rows)
        assertSnapshot(of: host, as: .image(on: .iPhone13, traits: UITraitCollection(userInterfaceStyle: .light)), named: "light")
        assertSnapshot(of: host, as: .image(on: .iPhone13, traits: UITraitCollection(userInterfaceStyle: .dark)), named: "dark")
    }

    @Test("Long product name at the largest accessibility text size")
    func largestText() {
        let host = UIHostingController(rootView: ProductRow(data: .longNameOffer).padding().frame(width: 390))
        assertSnapshot(of: host, as: .image(on: .iPhone13,
                                             traits: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)))
    }

    @Test("Cart line switches to a vertical layout at accessibility sizes")
    func cartLineAccessibility() {
        let line = CartLineViewData(id: "eggs", name: "Organic free-range large brown eggs, pack of 12",
                                    quantity: 2, quantityText: "Quantity 2", price: "€8.98")
        let host = UIHostingController(rootView: CartLineRow(data: line, increment: {}, decrement: {}).padding().frame(width: 390))
        assertSnapshot(of: host, as: .image(on: .iPhone13,
                                             traits: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge)))
    }
}
// The views' own preview samples are internal; tests keep their own.
private extension ProductRowViewData {
    static let milk = ProductRowViewData(id: "milk", name: "Whole Milk 1L", price: "€1.19", wasPrice: nil, badge: nil, thumbnailURL: nil)
    static let longNameOffer = ProductRowViewData(id: "eggs", name: "Organic free-range large brown eggs, pack of 12",
                                                  price: "€4.49", wasPrice: "€5.29", badge: .lowStock(count: 2), thumbnailURL: nil)
    static let soldOut = ProductRowViewData(id: "bread", name: "Sourdough Bread", price: "€3.20", wasPrice: nil, badge: .soldOut, thumbnailURL: nil)
}
#endif
