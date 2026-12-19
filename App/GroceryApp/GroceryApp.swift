import SwiftUI
import DesignSystem
import AppComposition

/// The whole app target: everything else lives in the package, where it can be tested through its public API.
@main
struct GroceryApp: App {
    @State private var composer = AppComposer.live()

    var body: some Scene {
        WindowGroup {
            RootView(composer: composer)
                .environment(\.imageLoader, composer.imageLoader)
        }
    }
}
