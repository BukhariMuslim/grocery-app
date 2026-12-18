# Grocery

[![CI](https://github.com/BukhariMuslim/grocery-app/actions/workflows/ci.yml/badge.svg)](https://github.com/BukhariMuslim/grocery-app/actions/workflows/ci.yml)

A grocery delivery app for iOS, built step by step by a series of eight courses on iOS engineering:
System Design, Networking, Persistence, UI and Presentation, Testing in Swift, Composition and Design Patterns,
Swift Concurrency and Memory, and Shipping iOS Apps. Following the courses in order ends with this code.

Search products, add them to a cart, check out with a delivery slot, and see and reorder past orders.
There's no real backend: in Debug the app talks to `FakeGroceryServer`, an in-process API with stock, orders,
delivery slots and product images, so everything runs offline.

## Running

Requires Xcode 27.2 and iOS 18 or later.

1. Open `App/GroceryApp.xcodeproj`.
2. Pick the **GroceryApp** scheme and an iPhone simulator.
3. Run, and sign in as the demo customer.

Launch arguments (Product → Scheme → Edit Scheme → Arguments):

| Argument | Effect |
|---|---|
| `-scenario offline` / `slow` / `serverError` | Every request fails offline, takes 2 seconds, or returns 503 |
| `-reset-state` | Start with an empty cart and no saved session |
| `-signed-in` | Skip the sign-in screen |
| `-disable-flag cartRecommendations` | Turn a feature flag off (`deliveryTracking` too) |

Deep links: `xcrun simctl openurl booted grocery://product/eggs`.

## Tests

```bash
swift test              # package tests on macOS, fast
scripts/test.sh         # all tests on the iOS simulator, with coverage, then builds the app
scripts/flaky.sh FeatureTests/SearchModelTests 50   # repeat one suite until it fails
scripts/coverage.sh     # coverage per module from the last run
```

After changing user-facing text, update the String Catalogs (English and Dutch):

```bash
xcodebuild build -scheme GroceryKit -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd
python3 scripts/update-strings.py
```

## Layout

| Path | What |
|---|---|
| `Sources/CoreModels` | Domain types and ports (`Money`, `Cart`, `ProductLoader`, …) |
| `Sources/Checkout` | Checkout rules: delivery options, discounts, reorder, slot policy |
| `Sources/HTTP`, `Sources/GroceryAPI` | Transport and the API's endpoints, DTOs and loaders |
| `Sources/FakeGroceryAPI` | The offline server used in Debug and tests |
| `Sources/Storage` | Cart file store, SwiftData order store, preferences, Keychain, cache policy |
| `Sources/Decorators` | Caching, fallback, logging and analytics decorators |
| `Sources/DesignSystem`, `Sources/*Feature` | Shared UI and the feature screens |
| `Sources/AppComposition` | Composition root, router, deep links, feature flags, root view |
| `App/` | The iOS app target: only the `@main` entry, Info.plist and the Xcode project |

`docs/COURSE-MAP.md` lists which course adds which part.
