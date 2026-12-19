// swift-tools-version: 6.2
import PackageDescription

// GroceryKit: the reference grocery delivery app built across the recommended courses.
// Each module is added by the course that teaches it; see docs/COURSE-MAP.md.
// The System Design course adds the first two, CoreModels and Checkout.
let package = Package(
    name: "GroceryKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    targets: [],
    swiftLanguageModes: [.v6]
)
