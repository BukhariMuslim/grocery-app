// swift-tools-version: 6.2
import PackageDescription

// GroceryKit: the reference grocery delivery app built across the recommended courses.
// Each module is added by the course that teaches it; see docs/COURSE-MAP.md.
let package = Package(
    name: "GroceryKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "GroceryKit", targets: ["CoreModels", "Checkout"]),
    ],
    targets: [
        // System Design
        .target(name: "CoreModels"),
        .target(name: "Checkout", dependencies: ["CoreModels"]),

        .testTarget(name: "CoreModelsTests", dependencies: ["CoreModels"]),
        .testTarget(name: "CheckoutTests", dependencies: ["Checkout"]),
    ],
    swiftLanguageModes: [.v6]
)
