import XCTest

/// A few journeys that must never break, through the real UI. The app is told at launch to start clean;
/// in Debug it always talks to the fake server, so runs are repeatable.
final class CheckoutJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-reset-state", "-signed-in", "-AppleLanguages", "(en)", "-AppleLocale", "en_IE"] + arguments
        app.launch()
        return app
    }

    @MainActor
    func testSearchAddAndCheckout() {
        let app = launch()

        app.buttons["product.milk"].tap()
        app.buttons["product.addToCart"].tap()
        XCTAssertTrue(app.staticTexts["Added to cart"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Cart"].tap()
        app.buttons["cart.checkout"].tap()

        let slot = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'slot.' AND isEnabled == true")).firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 5))
        slot.tap()
        // The payment section sits below a week of slots; the list only builds rows once they scroll into view.
        let payOnDelivery = app.buttons["payment.payOnDelivery"]
        for _ in 0..<6 where !payOnDelivery.isHittable { app.swipeUp() }
        payOnDelivery.tap()
        app.buttons["checkout.placeOrder"].tap()

        XCTAssertTrue(app.staticTexts["Order placed"].waitForExistence(timeout: 5))
        app.buttons["order.continueShopping"].tap()
        XCTAssertTrue(app.buttons["product.milk"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDeepLinkOpensTheProduct() {
        let app = launch()
        app.open(URL(string: "grocery://product/eggs")!)
        XCTAssertTrue(app.buttons["product.addToCart"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSignOutReturnsToSignIn() {
        let app = launch()
        app.tabBars.buttons["Orders"].tap()
        app.buttons["account.open"].tap()
        app.buttons["account.signOut"].tap()
        XCTAssertTrue(app.buttons["signIn.demo"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testOfflineShowsAMessageNotAnError() {
        let app = launch(["-scenario", "offline"])
        XCTAssertTrue(app.staticTexts["You're offline."].waitForExistence(timeout: 5))
    }
}
