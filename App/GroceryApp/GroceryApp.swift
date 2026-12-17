import SwiftUI

@main
struct GroceryApp: App {
    @State private var composer = AppComposer()

    var body: some Scene {
        WindowGroup {
            RootView(composer: composer)
                .environment(\.imageLoader, composer.imageLoader)
        }
    }
}
