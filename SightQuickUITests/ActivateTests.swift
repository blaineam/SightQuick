import XCTest

/// Activate a Range Target: the sample activation, the not-a-range-target
/// alert. The live camera / QR scanner rows are present but not driven.
@MainActor
final class ActivateTests: XCTestCase {

    /// The QR token printed on the bundled `vendor-sample.png`. Vision can't
    /// read barcodes in the iOS 27 simulator, so the app (DEBUG UI-test mode
    /// only) falls back to this when reading the *sample* fails; it still goes
    /// through the full offline Ed25519 verification.
    static let sampleToken = "SQV2.AQ0AAADaldUxaTFNSbiM4F8iVP19CURlbW9SYW5nZQ.Z8sTz_-kYB7HtHxy5GusK1-N-XIScYjXtdU0sa_O3Kf1JLqvSvnXvR9-BYVKZE3ycvobDxU6j0UbRFDOqK-VAw"

    private func openActivate(_ app: XCUIApplication) {
        app.el("home.activate").tap()
        wait(app.navigationBars["Activate Range Target"])
    }

    func testActivateSampleOpensRangeSession() {
        let app = launchApp(extra: ["-SQUITestVendorToken", Self.sampleToken])
        openActivate(app)
        app.el("activate.sample").tap()
        // The cover dismisses and the new range-target session is pushed.
        waitGone(app.navigationBars["Activate Range Target"], timeout: 20)
        let bar = app.navigationBars.matching(NSPredicate(format: "identifier BEGINSWITH 'Range target'")).firstMatch
        wait(bar, 15)
        app.scrollTo(app.el("session.rangeNote"))
        XCTAssertTrue(app.el("session.rangeNote").exists)
        XCTAssertTrue(app.el("session.serial").label.hasPrefix("SN "))
        XCTAssertFalse(app.el("session.sharePDF").exists)
        XCTAssertFalse(app.el("session.print").exists)
        // Free: the balance is untouched, and the target is listed on Home.
        app.goBack()
        waitFor(app.el("home.creditChip"), "label == '12 credits'")
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.session.' AND label BEGINSWITH 'Range target'"))
        XCTAssertEqual(rows.count, 1)
    }

    func testOptionsAndNonVendorImageShowsNotARangeTarget() {
        let app = launchApp(extra: ["-SQUITestActivateImage", "target"])
        openActivate(app)
        XCTAssertTrue(app.staticTexts["Bought a SightQuick target at a range?"].exists)
        XCTAssertTrue(app.el("activate.camera").label.hasPrefix("Scan"), "camera row present (not driven)")
        XCTAssertTrue(app.el("activate.photo").isHittable)
        XCTAssertTrue(app.el("activate.sample").isEnabled)
        app.el("activate.sample").tap()
        let alert = app.alerts["Not a Range Target"]
        wait(alert, 20)
        XCTAssertTrue(alert.staticTexts.element(matching: NSPredicate(format: "label BEGINSWITH 'No SightQuick range-target code found.'")).exists)
        alert.buttons["OK"].tap()
        waitGone(alert)
        // Still on Activate; nothing was created and no forgery recorded.
        XCTAssertTrue(app.navigationBars["Activate Range Target"].exists)
        app.el("activate.cancel").tap()
        wait(app.el("home.newTarget"))
        XCTAssertFalse(app.el("home.lockoutBanner").exists)
        XCTAssertTrue(app.el("home.activate").isEnabled)
    }
}
