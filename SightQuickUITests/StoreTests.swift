import XCTest

/// The target packs on the plans screen. UI-test mode never reaches StoreKit: it offers the static packs, and buying
/// calls an in-memory stub (the real StoreKit path is unit tested in SightQuickTests/CreditStoreTests via StoreKitTest).
@MainActor
final class StoreTests: XCTestCase {

    private func openStore(_ app: XCUIApplication) {
        app.el("home.creditChip").tap()
        wait(app.el("SuiteShowcaseHeadline"))
    }

    /// The line above the packs: the balance, then what a credit is.
    private func balanceLine(_ app: XCUIApplication, _ balance: String) -> XCUIElement {
        app.staticTexts.element(matching: NSPredicate(format: "label BEGINSWITH %@", "\(balance). One credit makes one target."))
    }

    func testStoreShowsPacksAndPurchaseGrantsCredits() {
        let app = launchApp()
        openStore(app)
        app.scrollTo(balanceLine(app, "12 credits remaining"))
        XCTAssertTrue(balanceLine(app, "12 credits remaining").exists)
        for (credits, name, price) in [(5, "5 targets", "$8.99"), (20, "20 targets", "$29.99"), (1, "1 target", "$1.99")] {
            let tile = app.el("SuiteOffer.com.blainemiller.SightQuick.credits\(credits)")
            XCTAssertTrue(tile.exists, "pack \(credits) in the buy panel")
            XCTAssertTrue(tile.label.contains(name), "\(credits): \(tile.label)")
            XCTAssertTrue(tile.label.contains(price), "\(credits): \(tile.label)")
        }

        // The (stub) purchase grants the pack; Home's chip follows.
        app.el("SuiteOffer.com.blainemiller.SightQuick.credits5").tap()
        app.el("SuiteShowcaseBuy").tap()
        waitFor(app.el("home.creditChip"), "label == '17 credits'")
    }

    func testThePlansButtonOpensThePlans() {
        let app = launchApp()
        let plans = app.buttons["SuitePlansButton"]
        XCTAssertTrue(plans.waitForExistence(timeout: 10))
        plans.tap()
        wait(app.el("SuiteShowcaseHeadline"))
    }

    func testSingularCreditCaption() {
        let app = launchApp(credits: 1)
        openStore(app)
        app.scrollTo(balanceLine(app, "1 credit remaining"))
        XCTAssertTrue(balanceLine(app, "1 credit remaining").exists)
        app.el("SuiteOffer.com.blainemiller.SightQuick.credits1").tap()
        app.el("SuiteShowcaseBuy").tap()
        waitFor(app.el("home.creditChip"), "label == '2 credits'")
        openStore(app)
        app.scrollTo(balanceLine(app, "2 credits remaining"))
        XCTAssertTrue(balanceLine(app, "2 credits remaining").exists)
    }
}
