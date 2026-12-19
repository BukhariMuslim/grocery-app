import SwiftUI
import DesignSystem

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
