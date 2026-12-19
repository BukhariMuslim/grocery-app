# Course map

Each recommended course adds part of this app. Following the courses in order, a learner ends with the same code
as this repository. The `starter` tag is the empty package; the `checkpoint/<n>-<course>` tags mark the state after
each course (see the README). They sit on their own line of history, one commit per course, so
`git diff checkpoint/3-persistence checkpoint/4-ui-and-presentation` shows exactly what a course adds.

| # | Course | Adds | Status |
|---|---|---|---|
| 1 | System Design | `CoreModels` (Money, IDs, Product, Cart, Order, DeliverySlot), `Checkout` (delivery options, payments boundary, PlaceOrderUseCase, DiscountPolicy, ReorderService) | built |
| 2 | Networking | `HTTP` (client, endpoints, auth and retry decorators), `GroceryAPI` (endpoints, DTOs, remote loaders), `FakeGroceryAPI` (offline server for the app and tests) | built |
| 3 | Persistence | `Storage`: `FileCartStore` (versioned, migrates v1), `SwiftDataOrderStore`, `Preferences`, `KeychainTokenStore`, `CataloguePolicy`, `FileCatalogueStore`; ports `CartStore`, `OrderStore`, `CatalogueStore` in `CoreModels` | built |
| 4 | UI and Presentation | `DesignSystem`, feature modules (`SearchFeature`, `ProductDetailFeature`, `CartFeature`, `CheckoutFeature`, `OrderHistoryFeature`) with English and Dutch String Catalogs, and the iOS app in `App/` (a first, small `AppComposer`) | built |
| 5 | Testing in Swift | `DeliverySlotPolicy` (injected clock), `NotificationPermission` + `DeliveryUpdatesModel`, leak tests, snapshot tests (swift-snapshot-testing), acceptance tests and screen snapshots through `AppComposer` (`Tests/AppCompositionTests`), no `@testable` (tests use the public API), random/parallel tests, `scripts/test.sh`, `flaky.sh`, `coverage.sh` | built |
| 6 | Composition and Design Patterns | `AppComposition` module (the app target holds only `@main`): `AppComposer` with lifetimes (app-wide, `UserScope` per customer, per-flow checkout), `Decorators` (caching, fallback, logging, tracked search), cart recommendations with `NoRecommendations`, `LegacyDeliveryTrackingAdapter`, `Route`/`Router`, deep links (`grocery://`), `FeatureFlags`, sign in and out | built |
| 7 | Swift Concurrency and Memory | `ThumbnailLoader` shares in-flight downloads, live delivery tracking (`DeliveryTracking.updates(for:)`, `DeliveryTrackerModel`) with leak tests, `async let` on the Orders screen, `SwiftDataOrderStore` as a model actor | built |
| 8 | Shipping iOS Apps | Nothing new: explains CI, configurations, delivery and monitoring, using `ci.yml` and `testflight.yml` (off without App Store Connect secrets) as examples | explained, not built |

## Shared model (every course uses these exact types)

- `Money(amount:currency:)` stores a `Decimal`. Shorthands: `Money(4.99)` (euros) and `Money(minorUnits: 499, currency: .eur)`. `Money.zero` adds to any currency.
- `ProductID`, `OrderID`, `CustomerID`, `DeliverySlotID`: `ProductID(rawValue: "milk")` or a string literal, `"milk"`.
- `Product(id:name:price:wasPrice:stock:imageURL:)`, `isInStock`.
- `Cart`: lines change only through `add(_:quantity:)`, `setQuantity(_:of:)`, `remove(_:)`; 20 per product at most.
- `OrderSubmitting.submit(_ request: PlaceOrderRequest) async throws -> Order`; `PlaceOrderRequest(cart:slot:delivery:discountCode:)` throws `emptyCart` or `noDeliverySlot`.
- Ports in `CoreModels`: `ProductLoader`, `ProductSearch`, `DeliverySlotLoading`, `OrderHistoryLoading`, all throwing `LoadError`.
- `HTTPClient.data(for:) async throws -> (Data, HTTPURLResponse)`; base URL `https://api.example.com`, served by `FakeGroceryServer` in development and tests.

## Running it

The app: open `App/GroceryApp.xcodeproj`, pick the GroceryApp scheme and an iPhone simulator, Run. In Debug it talks to
`FakeGroceryServer`, so no backend is needed. Launch arguments: `-scenario offline|slow|serverError`, `-reset-state`, `-signed-in`, `-disable-flag cartRecommendations|deliveryTracking`. Deep links: `xcrun simctl openurl booted grocery://product/eggs`.

After changing any user-facing string, update the String Catalogs:

```bash
xcodebuild build -scheme GroceryKit -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd
python3 scripts/update-strings.py
```

The package:

```bash
swift test                                    # macOS, fast
xcodebuild test -scheme GroceryKit -destination 'platform=iOS Simulator,name=iPhone 17'
```
