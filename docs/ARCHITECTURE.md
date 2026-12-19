# Architecture

Diagrams of how GroceryKit fits together, drawn from the code under `Sources/`. Use them as a map: read a
diagram, then open the file it points at. The last section lists what the diagrams show could be better.

What the app does is in [SPECS.md](SPECS.md); which course builds which part is in [COURSE-MAP.md](COURSE-MAP.md).

Notation in the class diagrams:

| Arrow | Meaning |
|-------|---------|
| `A ..\|> P` (dotted, hollow head) | `A` conforms to protocol `P` |
| `A *-- B` (filled diamond) | `A` creates and owns `B` |
| `A o-- B` (hollow diamond) | `A` holds `B`, which was passed in |
| `A --> B` | `A` uses or returns `B` |

Members shown are the ones that matter for the design, not every property. Mermaid reads any member with brackets
as a method, so a stored closure is written `closure of Order -> Void` instead of `(Order) -> Void`.

## 1. Modules

The SwiftPM targets in [`Package.swift`](../Package.swift) and the app target. An arrow points at a dependency.
`CoreModels` depends on nothing; `AppComposition` is the only module that knows every other one.

```mermaid
flowchart TD
    App["GroceryApp (app target, @main)"] --> AppComposition

    subgraph Composition
        AppComposition
        Decorators
    end
    subgraph Features
        SearchFeature
        ProductDetailFeature
        CartFeature
        CheckoutFeature
        OrderHistoryFeature
        DesignSystem
    end
    subgraph Infrastructure
        GroceryAPI
        FakeGroceryAPI["FakeGroceryAPI (Debug only)"]
        HTTP
        Storage
    end
    subgraph Domain
        Checkout
        CoreModels
    end

    AppComposition --> Decorators & GroceryAPI & FakeGroceryAPI & Storage & HTTP
    AppComposition --> SearchFeature & ProductDetailFeature & CartFeature & CheckoutFeature & OrderHistoryFeature
    AppComposition --> DesignSystem & Checkout & CoreModels

    Decorators --> Checkout & CoreModels

    SearchFeature --> DesignSystem
    ProductDetailFeature --> DesignSystem
    CartFeature --> DesignSystem
    CheckoutFeature --> DesignSystem & Checkout
    OrderHistoryFeature --> DesignSystem & Checkout
    DesignSystem --> CoreModels
    SearchFeature & ProductDetailFeature & CartFeature & CheckoutFeature & OrderHistoryFeature --> CoreModels

    GroceryAPI --> HTTP & CoreModels
    FakeGroceryAPI --> Checkout & HTTP & CoreModels
    Storage --> CoreModels

    Checkout --> CoreModels
```

Things to notice:

- Features never import `GroceryAPI`, `HTTP` or `Storage`. They see only protocols from `CoreModels` and `Checkout`,
  so a feature can be tested with a fake in a few lines.
- `GroceryAPI` doesn't import `Checkout`. It places orders and reads availability in its own terms
  (`RemoteOrderPlacer`, `RemoteAvailability`); two small adapters in `AppComposition` connect them to checkout's ports.
- `FakeGroceryAPI` does not import `GroceryAPI`: it speaks the same JSON through its own copy of the wire types.
  It does import `Checkout`, so the fake server prices and checks orders with the same rules as the app.

## 2. Domain models (`CoreModels`)

Value types with no dependencies. `Money` keeps amounts as `Decimal` rounded to cents; identifiers are wrapper
types so a `ProductID` can't be passed where an `OrderID` is expected.

```mermaid
classDiagram
    class Money {
        <<struct>>
        +amount: Decimal
        +currency: Currency
        +minorUnits: Int
        +zero$ Money
        +init(minorUnits: Int, currency: Currency)
        +formatted(locale: Locale) String
        +plus(Money, Money)$ Money
        +minus(Money, Money)$ Money
        +times(Money, Int)$ Money
    }
    class Currency {
        <<struct>>
        +code: String
        +eur$ Currency
        +gbp$ Currency
    }
    class Product {
        <<struct>>
        +id: ProductID
        +name: String
        +price: Money
        +wasPrice: Money?
        +stock: Int
        +imageURL: URL?
        +isInStock: Bool
    }
    class Cart {
        <<struct>>
        +maxQuantityPerProduct$ Int = 20
        +lines: [CartLine]
        +updatedAt: Date
        +itemCount: Int
        +total: Money
        +add(Product, quantity: Int) throws CartError
        +setQuantity(Int, of: ProductID) throws CartError
        +remove(ProductID)
        +removeAll()
    }
    class CartLine {
        <<struct>>
        +productID: ProductID
        +name: String
        +unitPrice: Money
        +quantity: Int
        +subtotal: Money
    }
    class Order {
        <<struct>>
        +id: OrderID
        +placedAt: Date
        +lines: [CartLine]
        +deliveryFee: Money
        +discount: Money
        +status: OrderStatus
        +slotID: DeliverySlotID?
        +itemsTotal: Money
        +total: Money
    }
    class OrderSummary {
        <<struct>>
        +id: OrderID
        +placedAt: Date
        +total: Money
        +itemCount: Int
        +status: OrderStatus
        +init(Order)
    }
    class OrderStatus {
        <<enum>>
        placed
        picking
        outForDelivery
        delivered
        cancelled
        unknown(String)
    }
    class DeliverySlot {
        <<struct>>
        +id: DeliverySlotID
        +start: Date
        +end: Date
        +fee: Money
        +isAvailable: Bool
    }
    class DeliveryStatus {
        <<enum>>
        picking
        outForDelivery(eta: Date?)
        delivered
        unknown
    }
    class SearchPage {
        <<struct>>
        +products: [Product]
        +nextCursor: String?
    }
    class OrderPage {
        <<struct>>
        +orders: [Order]
        +nextCursor: String?
    }
    class LoadError {
        <<enum>>
        offline
        timedOut
        notFound
        serverUnavailable
        invalidData
        unexpectedStatus(Int)
        cancelled
        +init(Error)
        +init(status: Int)
    }
    class ProductID {
        <<struct>>
        +rawValue: String
    }
    class OrderID {
        <<struct>>
        +rawValue: String
    }
    class DeliverySlotID {
        <<struct>>
        +rawValue: String
    }
    class CustomerID {
        <<struct>>
        +rawValue: String
    }

    Money *-- Currency
    Product *-- Money : price, wasPrice
    Product --> ProductID
    Cart *-- "0..*" CartLine
    CartLine *-- Money
    CartLine --> ProductID
    Order *-- "1..*" CartLine
    Order *-- OrderStatus
    Order --> OrderID
    Order --> DeliverySlotID
    OrderSummary ..> Order : made from
    OrderSummary *-- OrderStatus
    DeliverySlot --> DeliverySlotID
    DeliverySlot *-- Money : fee
    SearchPage *-- "0..*" Product
    OrderPage *-- "0..*" Order
```

`Money`'s `+`, `-`, `*` and `<` operators are drawn as `plus`, `minus` and `times`.
Files: [`Money.swift`](../Sources/CoreModels/Money.swift), [`Cart.swift`](../Sources/CoreModels/Cart.swift),
[`Order.swift`](../Sources/CoreModels/Order.swift), [`Product.swift`](../Sources/CoreModels/Product.swift),
[`DeliverySlot.swift`](../Sources/CoreModels/DeliverySlot.swift), [`Identifiers.swift`](../Sources/CoreModels/Identifiers.swift),
[`Catalogue.swift`](../Sources/CoreModels/Catalogue.swift), [`LoadError.swift`](../Sources/CoreModels/LoadError.swift),
[`Composition.swift`](../Sources/CoreModels/Composition.swift).

## 3. Ports (`CoreModels`)

The protocols features depend on. Each is one or two methods; the adapters in sections 5 and 6 implement them.

```mermaid
classDiagram
    class ProductLoader {
        <<protocol>>
        +load(ProductID) async throws LoadError Product
    }
    class ProductSearch {
        <<protocol>>
        +search(String, cursor: String?) async throws LoadError SearchPage
    }
    class DeliverySlotLoading {
        <<protocol>>
        +slots(for postcode: String) async throws LoadError [DeliverySlot]
    }
    class OrderHistoryLoading {
        <<protocol>>
        +orders(cursor: String?) async throws LoadError OrderPage
    }
    class RecommendationLoading {
        <<protocol>>
        +recommendations(for: Cart) async throws [Product]
    }
    class DeliveryTracking {
        <<protocol>>
        +status(of: OrderID) async throws DeliveryStatus
        +updates(for: OrderID, every: Duration) AsyncStream
    }
    class CartAdding {
        <<protocol>>
        +add(Product, quantity: Int) async throws
    }
    class ImageLoading {
        <<protocol>>
        +thumbnail(for: URL, maxPixelSize: Int) async throws Data
    }
    class ProductCache {
        <<protocol>>
        +save(Product) async throws
        +product(ProductID) async throws Product?
    }
    class CartStore {
        <<protocol>>
        +load() async throws Cart?
        +save(Cart) async throws
        +delete() async throws
    }
    class OrderStore {
        <<protocol>>
        +recentOrders(limit: Int) async throws [OrderSummary]
        +save([OrderSummary]) async throws
    }
    class CatalogueStore {
        <<protocol>>
        +load() async throws CachedCatalogue?
        +save(CachedCatalogue) async throws
    }
    class NoRecommendations {
        <<struct>>
    }
    class InMemoryCartStore {
        <<actor>>
    }
    NoRecommendations ..|> RecommendationLoading
    InMemoryCartStore ..|> CartStore
```

`updates(for:every:)` is a protocol extension: every `DeliveryTracking` gets polling as an `AsyncStream<DeliveryStatus>`.

## 4. Checkout rules (`Checkout`)

The business rules for placing an order. Each rule is a small `Sendable` value with its clock injected, so tests
pin the time. A `PlaceOrderRequest` can only be made for a non-empty cart with a slot; `PlaceOrderUseCase` hands
it to an `OrderSubmitting` and records the order.

```mermaid
classDiagram
    class DeliveryOption {
        <<protocol>>
        +id: String
        +name: String
        +showsBadge: Bool
        +fee(for itemsTotal: Money, slotFee: Money) Money
    }
    class StandardDelivery {
        <<struct>>
        +id = "standard"
        +fee() free over 50, else slot fee
    }
    class ExpressDelivery {
        <<struct>>
        +id = "express"
        +fee() always 9.99
    }
    class DeliverySlotPolicy {
        <<struct>>
        +sameDayCutoffHour$ Int = 14
        -now: closure -> Date
        -calendar: Calendar
        +canBookSameDay() Bool
        +isBookable(DeliverySlot) Bool
        +storeCalendar(timeZone)$ Calendar
    }
    class DiscountPolicy {
        <<struct>>
        -now: closure -> Date
        +apply(DiscountCode, to: Money) throws DiscountError Money
    }
    class DiscountCode {
        <<enum>>
        percent(Int, expires: Date, minimumSpend: Money)
        +known$ [String: DiscountCode]
    }
    class DiscountError {
        <<enum>>
        expired
        belowMinimumSpend(Money)
    }
    class PlaceOrderUseCase {
        <<struct>>
        -orders: OrderSubmitting
        -analytics: AnalyticsTracking
        +execute(PlaceOrderRequest) async throws Order
    }
    class OrderSubmitting {
        <<protocol>>
        +submit(PlaceOrderRequest) async throws Order
    }
    class PlaceOrderRequest {
        <<struct>>
        +cart: Cart
        +slot: DeliverySlotID
        +delivery: any DeliveryOption
        +discountCode: String?
        +init(cart, slot: DeliverySlotID?, delivery, discountCode) throws CheckoutError
    }
    class AnalyticsTracking {
        <<protocol>>
        +track(String)
    }
    class NoAnalytics {
        <<struct>>
    }
    class CheckoutError {
        <<enum>>
        emptyCart
        noDeliverySlot
        outOfStock([ProductID])
        slotUnavailable
        discountRejected
    }
    class CheckoutPricing {
        <<struct>>
        +items: Money
        +delivery: Money
        +discount: Money?
        +total: Money
        +init(cart, slot, delivery, discount, policy)
    }
    class ReorderService {
        <<struct>>
        -catalogue: CatalogueQuerying
        +reorder(PastOrder, into: Cart) async throws ReorderResult
    }
    class CatalogueQuerying {
        <<protocol>>
        +availability(of: [ProductID]) async throws stock and price by ProductID
    }
    class PastOrder {
        <<struct>>
        +id: OrderID
        +placedAt: Date
        +lines: [PastOrderLine]
    }
    class PastOrderLine {
        <<struct>>
        +productID: ProductID
        +name: String
        +quantity: Int
    }
    class ReorderResult {
        <<struct>>
        +cart: Cart
        +skipped: [String]
        +reduced: [String]
    }
    class PaymentAuthorizer {
        <<protocol>>
        +authorize(Money, for: OrderID) async throws PaymentError AuthorizationID
    }
    class PaymentMethod {
        <<protocol>>
        +displayName: String
        +charge(Money) async throws
    }
    class RefundablePaymentMethod {
        <<protocol>>
        +refund(Money) async throws
    }

    StandardDelivery ..|> DeliveryOption
    ExpressDelivery ..|> DeliveryOption
    DiscountPolicy --> DiscountCode
    DiscountPolicy --> DiscountError
    CheckoutPricing --> DeliveryOption
    CheckoutPricing --> DiscountPolicy
    PlaceOrderUseCase o-- OrderSubmitting
    PlaceOrderUseCase o-- AnalyticsTracking
    PlaceOrderUseCase --> PlaceOrderRequest
    OrderSubmitting --> PlaceOrderRequest
    PlaceOrderRequest --> CheckoutError
    PlaceOrderRequest --> DeliveryOption
    NoAnalytics ..|> AnalyticsTracking
    ReorderService o-- CatalogueQuerying
    ReorderService --> PastOrder
    ReorderService --> ReorderResult
    PastOrder *-- "1..*" PastOrderLine
    RefundablePaymentMethod --|> PaymentMethod
```

Files: [`DeliveryOption.swift`](../Sources/Checkout/DeliveryOption.swift), [`DeliverySlotPolicy.swift`](../Sources/Checkout/DeliverySlotPolicy.swift),
[`DiscountPolicy.swift`](../Sources/Checkout/DiscountPolicy.swift), [`Ordering.swift`](../Sources/Checkout/Ordering.swift),
[`CheckoutPricing.swift`](../Sources/Checkout/CheckoutPricing.swift), [`Reorder.swift`](../Sources/Checkout/Reorder.swift),
[`Payment.swift`](../Sources/Checkout/Payment.swift).

### Checkout screen models (`CheckoutFeature`)

How the checkout screen uses those rules. `CheckoutSession` is the shared state for one checkout; the three
picker models write to it and `CheckoutModel` reads it to price and place the order.

```mermaid
classDiagram
    class CheckoutModel {
        <<MainActor Observable>>
        +slot: SlotPickerModel
        +payment: PaymentPickerModel
        +promo: PromoCodeModel
        +isPlacingOrder: Bool
        +errorMessage: String?
        -session: CheckoutSession
        -placeOrder: PlaceOrderUseCase
        -policy: DiscountPolicy
        -cart: closure -> Cart
        -onPlaced: closure of Order async -> Void
        +canPlaceOrder: Bool
        +pricing: CheckoutPricing
        +totalText: String
        +placeOrderTapped() async
    }
    class CheckoutSession {
        <<MainActor Observable>>
        +slot: DeliverySlot?
        +delivery: any DeliveryOption
        +paymentMethod: PaymentChoice?
        +discount: AppliedDiscount?
    }
    class AppliedDiscount {
        <<struct>>
        +code: String
        +rule: DiscountCode
    }
    class SlotPickerModel {
        <<MainActor Observable>>
        +deliveryOptions: [any DeliveryOption]
        +days: [(day, slots)]
        -loader: DeliverySlotLoading
        -policy: DeliverySlotPolicy
        -itemsTotal: closure -> Money
        -postcode: String
        +onAppear() async
        +select(DeliverySlot)
        +select(any DeliveryOption)
        +feeText(DeliverySlot) String
    }
    class PaymentPickerModel {
        <<MainActor Observable>>
        +selected: PaymentChoice?
        +select(PaymentChoice)
    }
    class PromoCodeModel {
        <<MainActor Observable>>
        +code: String
        +message: String?
        -policy: DiscountPolicy
        -codes: [String: DiscountCode]
        -itemsTotal: closure -> Money
        +apply()
    }
    class PaymentChoice {
        <<enum>>
        payOnDelivery
        giftCard
    }

    CheckoutModel o-- SlotPickerModel
    CheckoutModel o-- PaymentPickerModel
    CheckoutModel o-- PromoCodeModel
    CheckoutModel o-- CheckoutSession
    CheckoutModel o-- PlaceOrderUseCase
    CheckoutModel o-- DiscountPolicy
    CheckoutModel ..> CheckoutPricing : formats
    SlotPickerModel o-- CheckoutSession
    PaymentPickerModel o-- CheckoutSession
    PromoCodeModel o-- CheckoutSession
    SlotPickerModel o-- DeliverySlotLoading
    SlotPickerModel o-- DeliverySlotPolicy
    PromoCodeModel o-- DiscountPolicy
    CheckoutSession --> DeliveryOption
    CheckoutSession --> PaymentChoice
    CheckoutSession *-- AppliedDiscount
    AppliedDiscount --> DiscountCode

    class PlaceOrderUseCase {
        <<struct>>
    }
    class DiscountPolicy {
        <<struct>>
    }
    class DeliverySlotPolicy {
        <<struct>>
    }
    class DeliverySlotLoading {
        <<protocol>>
    }
    class DeliveryOption {
        <<protocol>>
    }
    class DiscountCode {
        <<enum>>
    }
```

File: [`CheckoutModels.swift`](../Sources/CheckoutFeature/CheckoutModels.swift).

## 5. Networking (`HTTP`, `GroceryAPI`, `FakeGroceryAPI`)

One port, `HTTPClient`, with a real adapter, two decorators and an in-process fake server. Every `Remote…` type in
`GroceryAPI` adapts it to one of the domain ports from section 3.

```mermaid
classDiagram
    class HTTPClient {
        <<protocol>>
        +data(for: URLRequest) async throws (Data, HTTPURLResponse)
    }
    class URLSessionHTTPClient {
        <<final class>>
        -session: URLSession
        +apiConfiguration(cache)$ URLSessionConfiguration
    }
    class AuthenticatedHTTPClient {
        <<final class, decorator>>
        -decoratee: HTTPClient
        -tokenProvider: closure async throws -> String
    }
    class RetryingHTTPClient {
        <<final class, decorator>>
        -decoratee: HTTPClient
        -maxAttempts: Int
        -sleep: closure of Duration async throws -> Void
        -isSafeToRetry(URLRequest) Bool
    }
    class FakeGroceryServer {
        <<final class, Debug>>
        +baseURL$ URL
        +scenario: Scenario
        +requests: [URLRequest]
        -state: Mutex~State~
        +setStock(Int, for: ProductID)
    }
    class FakeGroceryURLProtocol {
        <<URLProtocol>>
    }
    class LegacyTrackingClient {
        <<final class, Debug>>
        +fetchTracking(orderNumber, completion)
    }
    class Endpoint {
        <<struct>>
        +path: String
        +method: String
        +queryItems: [URLQueryItem]
        +body: Data?
        +headers: [String: String]
        +request(baseURL: URL) URLRequest
    }
    class GroceryEndpoints {
        <<enum, namespace>>
        +search(String, cursor)$ Endpoint
        +product(ProductID)$ Endpoint
        +availability([ProductID])$ Endpoint
        +deliverySlots(postcode)$ Endpoint
        +placeOrder(Data, idempotencyKey)$ Endpoint
        +recommendations(for)$ Endpoint
        +orders(cursor)$ Endpoint
    }
    class GroceryAPIClient {
        <<struct>>
        +client: HTTPClient
        +baseURL: URL
        +send(Endpoint) async throws LoadError (Data, HTTPURLResponse)
        +sending(through: HTTPClient) GroceryAPIClient
    }

    URLSessionHTTPClient ..|> HTTPClient
    AuthenticatedHTTPClient ..|> HTTPClient
    RetryingHTTPClient ..|> HTTPClient
    FakeGroceryServer ..|> HTTPClient
    AuthenticatedHTTPClient o-- HTTPClient : decoratee
    RetryingHTTPClient o-- HTTPClient : decoratee
    FakeGroceryURLProtocol --> FakeGroceryServer
    LegacyTrackingClient o-- FakeGroceryServer
    GroceryAPIClient o-- HTTPClient
    GroceryAPIClient --> Endpoint
    GroceryEndpoints --> Endpoint
```

The adapters. Each `Remote…` class in `GroceryAPI` is given a `GroceryAPIClient`, builds an `Endpoint` from
`GroceryEndpoints`, and maps the response DTO to a domain type. Checkout's two ports are implemented in
`AppComposition`, by adapters that wrap a `GroceryAPI` class and translate its types.

```mermaid
classDiagram
    class GroceryAPIClient {
        <<struct>>
    }
    class RemoteProductLoader
    class RemoteProductSearch
    class RemoteDeliverySlotLoader
    class RemoteOrderHistory
    class RemoteRecommendations
    class RemoteAvailability {
        +availability(of: [ProductID]) async throws stock and price by ProductID
    }
    class RemoteOrderPlacer {
        -makeIdempotencyKey: closure -> String
        +place(NewOrder) async throws Order
    }
    class NewOrder {
        <<struct>>
        +cart: Cart
        +slot: DeliverySlotID
        +deliveryOptionID: String
        +discountCode: String?
    }
    class OrderRefusal {
        <<enum>>
        outOfStock([ProductID])
        slotUnavailable
        discountRejected
    }
    class RemoteCatalogueQuery {
        <<struct, AppComposition>>
        -availability: RemoteAvailability
    }
    class RemoteOrderSubmitter {
        <<struct, AppComposition>>
        -placer: RemoteOrderPlacer
        +submit(PlaceOrderRequest) async throws Order
    }
    class ProductLoader {
        <<protocol>>
    }
    class ProductSearch {
        <<protocol>>
    }
    class DeliverySlotLoading {
        <<protocol>>
    }
    class OrderHistoryLoading {
        <<protocol>>
    }
    class RecommendationLoading {
        <<protocol>>
    }
    class CatalogueQuerying {
        <<protocol, Checkout>>
    }
    class OrderSubmitting {
        <<protocol, Checkout>>
    }
    class LegacyDeliveryTrackingAdapter {
        <<struct, AppComposition, Debug>>
        +client: LegacyTrackingClient
        +status(of: OrderID) async throws DeliveryStatus
    }
    class DeliveryTracking {
        <<protocol>>
    }

    RemoteProductLoader ..|> ProductLoader
    RemoteProductSearch ..|> ProductSearch
    RemoteDeliverySlotLoader ..|> DeliverySlotLoading
    RemoteOrderHistory ..|> OrderHistoryLoading
    RemoteRecommendations ..|> RecommendationLoading
    RemoteCatalogueQuery ..|> CatalogueQuerying
    RemoteOrderSubmitter ..|> OrderSubmitting
    LegacyDeliveryTrackingAdapter ..|> DeliveryTracking

    RemoteProductLoader o-- GroceryAPIClient
    RemoteProductSearch o-- GroceryAPIClient
    RemoteDeliverySlotLoader o-- GroceryAPIClient
    RemoteOrderHistory o-- GroceryAPIClient
    RemoteRecommendations o-- GroceryAPIClient
    RemoteAvailability o-- GroceryAPIClient
    RemoteOrderPlacer o-- GroceryAPIClient
    RemoteOrderPlacer --> NewOrder
    RemoteOrderPlacer --> OrderRefusal
    RemoteCatalogueQuery o-- RemoteAvailability
    RemoteOrderSubmitter o-- RemoteOrderPlacer
```

Files: [`HTTPClient.swift`](../Sources/HTTP/HTTPClient.swift), [`Decorators.swift`](../Sources/HTTP/Decorators.swift),
[`Endpoint.swift`](../Sources/HTTP/Endpoint.swift), [`RemoteLoaders.swift`](../Sources/GroceryAPI/RemoteLoaders.swift),
[`GroceryEndpoints.swift`](../Sources/GroceryAPI/GroceryEndpoints.swift), [`FakeGroceryServer.swift`](../Sources/FakeGroceryAPI/FakeGroceryServer.swift),
[`LegacyDeliveryTrackingAdapter.swift`](../Sources/AppComposition/LegacyDeliveryTrackingAdapter.swift),
[`CheckoutAdapters.swift`](../Sources/AppComposition/CheckoutAdapters.swift).

## 6. Storage and decorators (`Storage`, `Decorators`)

Storage adapters for the ports in section 3, and the decorators that wrap a `ProductLoader` or `ProductSearch`
without the feature knowing.

```mermaid
classDiagram
    class CartStore {
        <<protocol>>
    }
    class OrderStore {
        <<protocol>>
    }
    class CatalogueStore {
        <<protocol>>
    }
    class ProductCache {
        <<protocol>>
    }
    class FileCartStore {
        <<actor>>
        -fileURL: URL
        +load() throws Cart?
        +save(Cart) throws
        +delete() throws
        -migrate(StoredCartV1)$ Cart
    }
    class SwiftDataOrderStore {
        <<actor, ModelActor>>
        +recentOrders(limit: Int) throws [OrderSummary]
        +save([OrderSummary]) throws
        +makeContainer(inMemory: Bool)$ ModelContainer
    }
    class FileCatalogueStore {
        <<actor>>
        -fileURL: URL
    }
    class LocalCatalogueLoader {
        <<final class>>
        -store: CatalogueStore
        -now: closure -> Date
        +freshCatalogue() async throws [Product]?
    }
    class InMemoryProductCache {
        <<actor>>
        -products: [ProductID: Product]
    }
    class KeychainTokenStore {
        <<struct>>
        +service: String
        +save(String, account: String) throws
        +token(account: String) throws String?
        +delete(account: String)
    }
    class Preferences {
        <<struct>>
        +hasSeenOnboarding: Bool
        +prefersSubstitutions: Bool
        +deliveryPostcode: String?
    }

    FileCartStore ..|> CartStore
    SwiftDataOrderStore ..|> OrderStore
    FileCatalogueStore ..|> CatalogueStore
    InMemoryProductCache ..|> ProductCache
    LocalCatalogueLoader o-- CatalogueStore
```

```mermaid
classDiagram
    class ProductLoader {
        <<protocol>>
        +load(ProductID) async throws LoadError Product
    }
    class ProductSearch {
        <<protocol>>
    }
    class ProductCache {
        <<protocol>>
    }
    class AnalyticsTracking {
        <<protocol, Checkout>>
    }
    class CachingProductLoader {
        -decoratee: ProductLoader
        -cache: ProductCache
    }
    class LocalProductLoader {
        -cache: ProductCache
    }
    class FallbackProductLoader {
        -primary: ProductLoader
        -fallback: ProductLoader
    }
    class LoggingProductLoader {
        -decoratee: ProductLoader
        -logger: Logger
    }
    class TrackedProductSearch {
        -decoratee: ProductSearch
        -analytics: AnalyticsTracking
    }
    class LoggerAnalytics {
        <<struct>>
    }

    CachingProductLoader ..|> ProductLoader
    LocalProductLoader ..|> ProductLoader
    FallbackProductLoader ..|> ProductLoader
    LoggingProductLoader ..|> ProductLoader
    TrackedProductSearch ..|> ProductSearch
    LoggerAnalytics ..|> AnalyticsTracking

    CachingProductLoader o-- ProductLoader : decoratee
    CachingProductLoader o-- ProductCache
    LocalProductLoader o-- ProductCache
    FallbackProductLoader o-- ProductLoader : primary, fallback
    LoggingProductLoader o-- ProductLoader : decoratee
    TrackedProductSearch o-- ProductSearch : decoratee
    TrackedProductSearch o-- AnalyticsTracking
```

How `AppComposer.makeProductLoader()` stacks them (the logging layer only in Debug):

```mermaid
flowchart LR
    Model[ProductDetailModel] --> Logging[LoggingProductLoader]
    Logging --> Fallback[FallbackProductLoader]
    Fallback -- primary --> Caching[CachingProductLoader]
    Caching --> Remote[RemoteProductLoader]
    Caching -- saves to --> Cache[(InMemoryProductCache)]
    Fallback -- fallback --> Local[LocalProductLoader]
    Local -- reads --> Cache
```

Files: [`FileCartStore.swift`](../Sources/Storage/FileCartStore.swift), [`SwiftDataOrderStore.swift`](../Sources/Storage/SwiftDataOrderStore.swift),
[`CatalogueCache.swift`](../Sources/Storage/CatalogueCache.swift), [`Preferences.swift`](../Sources/Storage/Preferences.swift),
[`ProductLoaderDecorators.swift`](../Sources/Decorators/ProductLoaderDecorators.swift), [`SearchDecorators.swift`](../Sources/Decorators/SearchDecorators.swift).

## 7. Composition root (`AppComposition`)

`AppComposer` is created once by the app's `@main` and builds everything. While someone is signed in it holds a
`UserScope`, which owns what belongs to that user: their cart and an HTTP client that sends their token. Both build
screens from one `AppServices` value. Feature models are made on demand by `make…Model()` and are not kept: screens
that need a customer (checkout, order history) are made by the `UserScope`, so they can't be asked for while nobody is
signed in.

```mermaid
classDiagram
    class AppComposer {
        <<MainActor Observable>>
        +baseURL: URL
        +httpClient: HTTPClient
        +imageLoader: ImageLoading
        +router: Router
        +userScope: UserScope?
        -services: AppServices
        -productCache: InMemoryProductCache
        -flags: FeatureFlags
        -tokenStore: KeychainTokenStore?
        -makeCartStore: closure of CustomerID -> CartStore
        -makeOrderStore: closure of CustomerID -> OrderStore?
        +live(arguments, locale)$ AppComposer
        +signIn(User)
        +signOut()
        +restoreSession()
        +makeProductLoader() ProductLoader
        +makeSearchModel() SearchModel
        +makeProductDetailModel(id) ProductDetailModel?
        +makeDeliveryTrackerModel() DeliveryTrackerModel?
        +makeDeliveryUpdatesModel() DeliveryUpdatesModel
    }
    class UserScope {
        <<MainActor>>
        +user: User
        +cart: CartModel
        +orderStore: OrderStore?
        +authenticatedClient: HTTPClient
        +deliveryPostcode: String
        -services: AppServices
        +makeCheckoutModel() CheckoutModel
        +makeOrderHistoryModel() OrderHistoryModel
    }
    class AppServices {
        <<struct, internal>>
        +httpClient: HTTPClient
        +api: GroceryAPIClient
        +router: Router
        +analytics: AnalyticsTracking
        +tracking: DeliveryTracking?
        +preferences: Preferences?
        +locale: Locale
        +now: closure -> Date
    }
    class User {
        <<struct>>
        +id: CustomerID
        +name: String
        +token: String
        +demo$ User
    }
    class Router {
        <<MainActor Observable>>
        +tab: Tab
        +shopPath: [Route]
        +ordersPath: [Route]
        +cartPath: [Route]
        +show(Route)
        +orderPlaced(OrderID)
        +open(URL)
        +reset()
    }
    class Route {
        <<enum>>
        product(ProductID)
        cart
        checkout
        orderConfirmation(OrderID)
        orders
        +init?(url: URL)
    }
    class FeatureFlags {
        <<struct>>
        +isEnabled(Flag) Bool
    }
    class ThumbnailLoader {
        <<actor, internal>>
        -client: HTTPClient
    }
    class ImageLoading {
        <<protocol>>
    }

    AppComposer *-- AppServices
    AppServices *-- Router
    UserScope o-- AppServices
    AppComposer *-- "0..1" UserScope
    AppComposer *-- ThumbnailLoader
    AppComposer o-- FeatureFlags
    ThumbnailLoader ..|> ImageLoading
    UserScope *-- User
    UserScope *-- CartModel
    UserScope *-- AuthenticatedHTTPClient
    Router --> Route

    class CartModel {
        <<MainActor Observable>>
    }
    class AuthenticatedHTTPClient {
        <<final class>>
    }
```

The feature models `AppComposer` and `UserScope` make, and what each one is given. Only ports cross into a feature; the concrete
adapter is chosen in the composition root.

```mermaid
classDiagram
    class AppComposer {
        <<MainActor Observable>>
    }
    class SearchModel {
        <<MainActor Observable>>
        -search: ProductSearch
        -actions: Actions
        -prefetcher: ThumbnailPrefetcher?
        +queryChanged(String)
        +loadNextPage() async
        +didSelect(ProductID)
    }
    class ProductDetailModel {
        <<MainActor Observable>>
        +state: State
        -loader: ProductLoader
        -cart: CartAdding
        +onAppear() async
        +addToCart() async
    }
    class CartModel {
        <<MainActor Observable>>
        +cart: Cart
        +recommended: [Product]
        -store: CartStore
        -recommendations: RecommendationLoading
        +add(Product, quantity) async throws
        +replace(with: Cart) async
        +clear() async
    }
    class CheckoutModel {
        <<MainActor Observable>>
    }
    class OrderHistoryModel {
        <<MainActor Observable>>
        +state: LoadState
        -loader: OrderHistoryLoading
        -store: OrderStore?
        -tracking: DeliveryTracking?
        -reorder: closure of Order async throws -> ReorderResult
        +load() async
        +reorderTapped(OrderID) async
    }
    class DeliveryTrackerModel {
        <<MainActor Observable>>
        -tracking: DeliveryTracking
        +track(order: OrderID) async
    }
    class DeliveryUpdatesModel {
        <<MainActor Observable>>
        -permission: NotificationPermission
        +turnOnTapped() async
    }
    class ThumbnailPrefetcher {
        <<DesignSystem>>
        -loader: ImageLoading
    }
    class CartAdding {
        <<protocol>>
    }

    AppComposer ..> SearchModel : makes
    AppComposer ..> ProductDetailModel : makes
    UserScope ..> CheckoutModel : makes
    UserScope ..> OrderHistoryModel : makes
    AppComposer ..> DeliveryTrackerModel : makes
    AppComposer ..> DeliveryUpdatesModel : makes
    CartModel ..|> CartAdding
    ProductDetailModel o-- CartAdding : the user's CartModel
    SearchModel o-- ThumbnailPrefetcher
```

`CheckoutModel` and `OrderHistoryModel` are given closures that reach back into the user's `CartModel` and the
`Router` (`onPlaced`, `reorder`, `cart`, `itemsTotal`), so the features never import each other.

Files: [`AppComposer.swift`](../Sources/AppComposition/AppComposer.swift), [`UserScope.swift`](../Sources/AppComposition/UserScope.swift),
[`Router.swift`](../Sources/AppComposition/Router.swift), [`Route.swift`](../Sources/AppComposition/Route.swift),
[`FeatureFlags.swift`](../Sources/AppComposition/FeatureFlags.swift).

## What to improve

Things the diagrams make visible. None is a bug today; each is a place where the next change will cost more than it
should. They make good exercises.

1. **Done: the order request was a growing parameter list.** `OrderSubmitting.submit(_:slot:delivery:discountCode:)`
   and `PlaceOrderUseCase.execute(_:slot:delivery:discountCode:)` gained a parameter with every checkout feature. Both
   now take one `PlaceOrderRequest`, so the next choice (payment) is a new property, not a new parameter on every
   conformance. Its initializer throws `emptyCart` or `noDeliverySlot`, so a request that exists can always be sent.
   [Ordering.swift](../Sources/Checkout/Ordering.swift).

2. **Done: the checkout rules existed twice.** `FakeGroceryServer` used to re-implement the delivery fee, the
   same-day cut-off and the discount in minor units, because `FakeGroceryAPI` didn't depend on `Checkout`; only the
   contract tests kept the copies in step. It now imports `Checkout` and calls `StandardDelivery`/`ExpressDelivery`,
   `DeliverySlotPolicy` and `DiscountPolicy`, so a rule change lands in one place. The contract tests still check
   the server and the app agree. [FakeGroceryServer.swift](../Sources/FakeGroceryAPI/FakeGroceryServer.swift),
   [Checkout/](../Sources/Checkout).

3. **Done: discount codes lived in two places.** `WELCOME10` used to be a literal in both
   `AppComposer.makeCheckoutModel()` and `FakeGroceryServer`, so a code could be valid on one side and unknown on the
   other. Both now read `DiscountCode.known` in `Checkout`. The app still checks a code before the server does,
   from its own copy of the table; with a real backend that table would come from the server (a lookup port or a
   validate-code endpoint) instead of being compiled in. [DiscountPolicy.swift](../Sources/Checkout/DiscountPolicy.swift).

4. **Done: `CheckoutSession` held the discount twice.** It had `discountCode: DiscountCode?` (for pricing) and
   `promoCode: String?` (for the server), set and cleared together by hand in `PromoCodeModel.apply()` and
   `placeOrderTapped()`. Now one `discount: AppliedDiscount?` holds both the code as entered and its rule, so they
   can't get out of step. [CheckoutModels.swift](../Sources/CheckoutFeature/CheckoutModels.swift).

5. **Done: `CheckoutModel` priced the order itself.** `deliveryFee`, `discountText` and `totalText` each re-applied
   `DiscountPolicy` and `DeliveryOption.fee`. The price is now a pure `CheckoutPricing` value in `Checkout`, tested
   on its own, and adding up like `Order.total`; the model builds one from the session and only formats it. Mapping
   `CheckoutError` to copy stays in the model, since that's presentation. The fake server still totals orders in
   minor units from its own stock; it could use `CheckoutPricing` too once it builds a `Cart`.
   [CheckoutPricing.swift](../Sources/Checkout/CheckoutPricing.swift), [CheckoutModels.swift](../Sources/CheckoutFeature/CheckoutModels.swift).

6. **Done: `AppComposer` knew too much.** It had fifteen stored properties and built the per-customer screens behind
   `guard let scope = userScope`, with a hard-coded postcode. `UserScope` now builds checkout and order history
   (non-optional: no customer, no scope to ask), both read one `AppServices` value, the delivery-tracking flag is
   applied once when the composer is made, and the postcode comes from `Preferences.deliveryPostcode`, falling back
   to the demo customer's. The `init` is still wide: it is the app's outer edge, where tests swap in fakes.
   [AppComposer.swift](../Sources/AppComposition/AppComposer.swift), [UserScope.swift](../Sources/AppComposition/UserScope.swift).

7. **Done: two clocks in one checkout.** The checkout gave `DeliverySlotPolicy` the injected `now` but built
   `DiscountPolicy(now: { Date() })`, so a test that pinned the time couldn't pin discount expiry. Both now use
   the injected clock. [UserScope.swift](../Sources/AppComposition/UserScope.swift).

8. **Done: networking depended on checkout.** `GroceryAPI` imported `Checkout` only so `RemoteOrderSubmitter` could
   conform to `OrderSubmitting` and decode 409/422 into `CheckoutError`, an arrow from infrastructure up into a rule
   module. Now `GroceryAPI` has `RemoteOrderPlacer` (taking a `NewOrder`, throwing `OrderRefusal`) and
   `RemoteAvailability`; `RemoteOrderSubmitter` and `RemoteCatalogueQuery` live in `AppComposition` as adapters, like
   `LegacyDeliveryTrackingAdapter`. [RemoteLoaders.swift](../Sources/GroceryAPI/RemoteLoaders.swift),
   [CheckoutAdapters.swift](../Sources/AppComposition/CheckoutAdapters.swift).

9. **Kept on purpose: the wire types exist twice.** `ProductDTO`, `OrderDTO`, `PlaceOrderRequestDTO` and friends are
   declared in both `GroceryAPI/DTOs.swift` and `FakeGroceryAPI/Wire.swift`. A shared wire module would make drift a
   compile error, but the fake stands in for a separate backend, and each copy changes for its own reason: the app's
   decodes leniently (lossy lists, unknown order statuses), the server's accepts older apps. What both share is the
   JSON contract, and the contract tests in `GroceryAPITests` state it, now for every endpoint, availability and
   recommendations included.
   [DTOs.swift](../Sources/GroceryAPI/DTOs.swift), [Wire.swift](../Sources/FakeGroceryAPI/Wire.swift),
   [GroceryAPIContractTests.swift](../Tests/GroceryAPITests/GroceryAPIContractTests.swift).

10. **Done: every `Remote…` adapter repeated the same init.** Seven classes each took `(client:baseURL:)` and built
    their own `GroceryAPIClient`. Now `GroceryAPIClient` is public, `AppServices` makes it once, and each adapter
    takes `init(api:)`; a signed-in `UserScope` derives its token-signing copy with `api.sending(through:)`. Where the
    API lives is one decision. [RemoteLoaders.swift](../Sources/GroceryAPI/RemoteLoaders.swift),
    [UserScope.swift](../Sources/AppComposition/UserScope.swift).

11. **Kept on purpose: ports and stores with no caller in the app.** `PaymentAuthorizer`, `PaymentMethod` and
    `RefundablePaymentMethod` have no conformers (checkout records a `PaymentChoice` instead), and `AppComposer`
    never builds `LocalCatalogueLoader` or `FileCatalogueStore`. They stay as course examples: the course quotes
    them to teach dependency inversion, substitution and cache policy, and wiring them in would mean building a
    payment step and offline search that nobody has asked for. A comment at each says so, so readers don't hunt
    for the caller. [Payment.swift](../Sources/Checkout/Payment.swift),
    [CatalogueCache.swift](../Sources/Storage/CatalogueCache.swift).

12. **Done: `RetryingHTTPClient` was never used.** `live()` now wraps the app's client with it, so search,
    products, slots, orders and thumbnails retry a 5xx or a dropped connection with backoff. It only retries GETs
    and requests carrying an `Idempotency-Key`, which placing an order sends, so no order is placed twice.
    [Decorators.swift](../Sources/HTTP/Decorators.swift), [AppComposer.swift](../Sources/AppComposition/AppComposer.swift).
