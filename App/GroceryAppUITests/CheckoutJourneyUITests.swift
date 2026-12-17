import XCTest

/// A few journeys that must never break, through the real UI. The app is told at launch to start clean;
/// in Debug it always talks to the fake server, so runs are repeatable.
final class CheckoutJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-reset-state", "-AppleLanguages", "(en)", "-AppleLocale", "en_IE"] + arguments
        app.launch()
        return app
    }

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
        app.buttons["payment.payOnDelivery"].tap()
        app.buttons["checkout.placeOrder"].tap()

        XCTAssertTrue(app.otherElements["order.confirmation"].waitForExistence(timeout: 5)
                      || app.staticTexts["Order placed"].waitForExistence(timeout: 5))
    }

    func testOfflineShowsAMessageNotAnError() {
        let app = launch(["-scenario", "offline"])
        XCTAssertTrue(app.staticTexts["You're offline."].waitForExistence(timeout: 5))
    }
}
