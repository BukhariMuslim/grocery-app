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
                                                    "CheckoutFeature", "OrderHistoryFeature"]),
        .library(name: "FakeGroceryAPI", targets: ["FakeGroceryAPI"]),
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

        .testTarget(name: "CoreModelsTests", dependencies: ["CoreModels"]),
        .testTarget(name: "CheckoutTests", dependencies: ["Checkout"]),
        .testTarget(name: "HTTPTests", dependencies: ["HTTP"]),
        .testTarget(name: "GroceryAPITests", dependencies: ["GroceryAPI", "FakeGroceryAPI", "HTTP", "Checkout"]),
        .testTarget(name: "StorageTests", dependencies: ["Storage"]),
        .testTarget(name: "FeatureTests", dependencies: ["DesignSystem", "SearchFeature", "ProductDetailFeature",
                                                         "CartFeature", "CheckoutFeature", "OrderHistoryFeature"]),
    ],
    swiftLanguageModes: [.v6]
)
