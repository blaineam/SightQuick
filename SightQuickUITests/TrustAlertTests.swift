import XCTest

/// The RootView "Range Target Problem" alert: a claim queued offline that the
/// (stubbed) CloudKit verdict reports as a duplicate warns — but never locks.
@MainActor
final class TrustAlertTests: XCTestCase {

    func testDuplicateClaimWarnsWithoutLocking() {
        let app = launchApp(.trustWarning)
        let alert = app.alerts["Range Target Problem"]
        wait(alert, 15)
        XCTAssertTrue(alert.staticTexts["This target was already activated on another device. Each target works once."].exists)
        alert.buttons["OK"].tap()
        waitGone(alert)
        waitFor(app.el("home.newTarget"), "hittable == true")
        XCTAssertFalse(app.el("home.lockoutBanner").exists)
        XCTAssertTrue(app.el("home.newTarget").isEnabled)
    }
}
