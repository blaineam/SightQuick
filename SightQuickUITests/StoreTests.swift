import XCTest

/// Credits store. UI-test mode never reaches StoreKit: it shows the static
/// packs, and buying calls an in-memory stub (the real StoreKit path is unit
/// tested in SightQuickTests/CreditStoreTests via StoreKitTest).
@MainActor
final class StoreTests: XCTestCase {

    private func openStore(_ app: XCUIApplication) {
        app.el("home.creditChip").tap()
        wait(app.navigationBars["Credits"])
    }

    func testStoreShowsPacksAndPurchaseGrantsCredits() {
        let app = launchApp()
        openStore(app)
        XCTAssertEqual(app.el("store.balance").label, "12")
        XCTAssertEqual(app.el("store.balanceCaption").label, "credits remaining")
        XCTAssertTrue(app.staticTexts.element(matching: NSPredicate(format: "label BEGINSWITH 'Each credit creates one uniquely-coded target'")).exists)
        for (credits, name, price) in [(1, "1 Target Credit", "$1.99"), (5, "5 Target Credits", "$8.99"),
                                      (20, "20 Target Credits", "$29.99")] {
            let pack = app.el("store.pack.\(credits)")
            app.scrollTo(pack)
            XCTAssertTrue(pack.staticTexts[name].exists, "pack \(credits) name")
            XCTAssertTrue(pack.staticTexts["\(credits) targets"].exists, "pack \(credits) count")
            XCTAssertEqual(app.el("store.pack.\(credits).buy").label, price)
        }
        XCTAssertFalse(app.staticTexts["Loading credit packs…"].exists)

        // The (stub) purchase grants the pack; Home's chip follows.
        app.el("store.pack.5.buy").tap()
        waitFor(app.el("store.balance"), "label == '17'")
        app.goBack()
        waitFor(app.el("home.creditChip"), "label == '17 credits'")
    }

    func testSingularCreditCaption() {
        let app = launchApp(credits: 1)
        openStore(app)
        XCTAssertEqual(app.el("store.balance").label, "1")
        XCTAssertEqual(app.el("store.balanceCaption").label, "credit remaining")
        app.el("store.pack.1.buy").tap()
        waitFor(app.el("store.balanceCaption"), "label == 'credits remaining'")
        XCTAssertEqual(app.el("store.balance").label, "2")
    }
}
