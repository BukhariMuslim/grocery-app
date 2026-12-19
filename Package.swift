// swift-tools-version: 6.2
import PackageDescription

// GroceryKit: the reference grocery delivery app built across the recommended courses.
// Each module is added by the course that teaches it; see docs/COURSE-MAP.md.
let package = Package(
    name: "GroceryKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "GroceryKit", targets: ["CoreModels", "Checkout", "HTTP", "GroceryAPI", "Storage", "DesignSystem",
                                                    "SearchFeature", "ProductDetailFeature", "CartFeature",
                                                    "CheckoutFeature", "OrderHistoryFeature", "Decorators",
                                                    "AppComposition"]),
        .library(name: "FakeGroceryAPI", targets: ["FakeGroceryAPI"]),
    ],
    dependencies: [
        // Testing in Swift: snapshot tests (test target only; the app doesn't link it).
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.18.0"),
    ],
    targets: [
        // System Design
        .target(name: "CoreModels"),
        .target(name: "Checkout", dependencies: ["CoreModels"]),

        // Networking
        .target(name: "HTTP"),
        .target(name: "GroceryAPI", dependencies: ["CoreModels", "HTTP"]),
        .target(name: "FakeGroceryAPI", dependencies: ["CoreModels", "Checkout", "HTTP"], resources: [.process("Fixtures")]),

        // Persistence
        .target(name: "Storage", dependencies: ["CoreModels"]),

        // UI and Presentation
        .target(name: "DesignSystem", dependencies: ["CoreModels"], resources: [.process("Resources")]),
        .target(name: "SearchFeature", dependencies: ["CoreModels", "DesignSystem"], resources: [.process("Resources")]),
        .target(name: "ProductDetailFeature", dependencies: ["CoreModels", "DesignSystem"], resources: [.process("Resources")]),
        .target(name: "CartFeature", dependencies: ["CoreModels", "DesignSystem"], resources: [.process("Resources")]),
        .target(name: "CheckoutFeature", dependencies: ["CoreModels", "Checkout", "DesignSystem"], resources: [.process("Resources")]),
        .target(name: "OrderHistoryFeature", dependencies: ["CoreModels", "Checkout", "DesignSystem"], resources: [.process("Resources")]),

        // Composition and Design Patterns
        .target(name: "Decorators", dependencies: ["CoreModels", "Checkout"]),
        // The composition root: the only module that knows every other one. The app target just starts it.
        // Main-actor by default, like an app target.
        .target(name: "AppComposition", dependencies: [
            "CoreModels", "Checkout", "HTTP", "GroceryAPI", "FakeGroceryAPI", "Storage", "Decorators", "DesignSystem",
            "SearchFeature", "ProductDetailFeature", "CartFeature", "CheckoutFeature", "OrderHistoryFeature",
        ], resources: [.process("Resources")], swiftSettings: [
            .defaultIsolation(MainActor.self),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
        ]),

        .testTarget(name: "CoreModelsTests", dependencies: ["CoreModels"]),
        .testTarget(name: "CheckoutTests", dependencies: ["Checkout"]),
        .testTarget(name: "HTTPTests", dependencies: ["HTTP"]),
        .testTarget(name: "GroceryAPITests", dependencies: ["GroceryAPI", "FakeGroceryAPI", "HTTP", "Checkout"]),
        .testTarget(name: "StorageTests", dependencies: ["Storage"]),
        .testTarget(name: "FeatureTests", dependencies: ["DesignSystem", "SearchFeature", "ProductDetailFeature",
                                                         "CartFeature", "CheckoutFeature", "OrderHistoryFeature"]),
        .testTarget(name: "DecoratorsTests", dependencies: ["Decorators", "Storage"]),
        // Testing in Swift
        .testTarget(name: "SnapshotTests", dependencies: [
            "SearchFeature", "CartFeature",
            .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
        ], exclude: ["__Snapshots__"]),
        .testTarget(name: "AppCompositionTests", dependencies: [
            "AppComposition", "CoreModels", "Checkout", "GroceryAPI", "Decorators", "FakeGroceryAPI", "Storage",
            "SearchFeature", "ProductDetailFeature", "CartFeature", "CheckoutFeature", "OrderHistoryFeature",
            .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
        ], exclude: ["__Snapshots__"]),
    ],
    swiftLanguageModes: [.v6]
)
