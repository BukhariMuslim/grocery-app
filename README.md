# Grocery

[![CI](https://github.com/BukhariMuslim/grocery-app/actions/workflows/ci.yml/badge.svg)](https://github.com/BukhariMuslim/grocery-app/actions/workflows/ci.yml)

A grocery delivery app for iOS, built step by step by a series of eight courses on iOS engineering:
System Design, Networking, Persistence, UI and Presentation, Testing in Swift, Composition and Design Patterns,
Swift Concurrency and Memory, and Shipping iOS Apps. Following the courses in order ends with this code.

Search products, add them to a cart, check out with a delivery slot, and see and reorder past orders.
What the app does, story by story, is in [docs/SPECS.md](docs/SPECS.md). There's no real backend: in Debug the app talks to `FakeGroceryServer`, an in-process API with stock, orders,
delivery slots and product images, so everything runs offline.

## Following along

Each course ends at a tag. Start from `starter`, or from the tag of the course before the one you're taking:

| Tag | After | Adds |
|---|---|---|
| `starter` | nothing yet | An empty package, CI and these docs |
| `checkpoint/1-system-design` | System Design | `CoreModels`, `Checkout` |
| `checkpoint/2-networking` | Networking | `HTTP`, `GroceryAPI`, `FakeGroceryAPI` |
| `checkpoint/3-persistence` | Persistence | `Storage` |
| `checkpoint/4-ui-and-presentation` | UI and Presentation | `DesignSystem`, the feature modules, the iOS app |
| `checkpoint/5-testing` | Testing in Swift | `AppComposition`, snapshot and acceptance tests |
| `checkpoint/6-composition` | Composition and Design Patterns | `Decorators`, sign-in, router, deep links, feature flags |
| `checkpoint/7-concurrency` | Swift Concurrency and Memory | Live delivery tracking; the finished app so far |

```bash
git switch -c my-app checkpoint/3-persistence                          # start the UI course from here
git diff checkpoint/3-persistence checkpoint/4-ui-and-presentation   # everything that course adds
```

Each course's last lesson ends with a **Build it** step: write the part yourself, then bring in that course's
reference tests and run them. They use only the public API, so they check your code, not this one:

```bash
git restore --source checkpoint/4-ui-and-presentation -- Package.swift Tests
swift test
```

Shipping iOS Apps, the eighth course, adds no code: it explains how the finished app would reach customers, using
`.github/workflows/ci.yml` and `testflight.yml` here as examples. The TestFlight workflow stays off without App Store
Connect secrets, and the Release build's `https://api.example.com` is a placeholder with no server behind it.

Every checkpoint builds and passes its tests on CI. This README describes the finished app on `main`;
the parts a checkpoint doesn't have yet are added by later courses.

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

`docs/SPECS.md` has the customer stories, scenarios and use cases, each with the tests that check it.
`docs/COURSE-MAP.md` lists which course adds which part.
`docs/ARCHITECTURE.md` maps the modules, models and classes in Mermaid diagrams, with a list of what could be improved.

## Licence

MIT, see [LICENSE](LICENSE). Copy any of it into your own projects.
