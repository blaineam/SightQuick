import XCTest

/// Home: populated / empty / locked states, the credit chip and the gear.
@MainActor
final class HomeTests: XCTestCase {

    func testPopulatedHomeShowsCreditsSessionsAndLadder() {
        let app = launchApp()
        XCTAssertEqual(app.el("home.creditChip").label, "12 credits")
        XCTAssertEqual(app.el("home.sessionList").label, "Recent targets")

        // Newest first: the fresh target, then the three demo sessions.
        let fresh = app.el("home.session.UITEST-FRESH-0001")
        XCTAssertEqual(fresh.label, "Savage 110 · 100 yd, Jun 1, 2024, No shots yet")
        XCTAssertEqual(app.el("home.session.DEMO-0001-AAAA").label,
                       "Tikka T3x .308 · 100 yd, May 29, 2024, Left 4, Down 3 clicks")
        XCTAssertTrue(app.el("home.session.DEMO-0002-BBBB").label.hasSuffix("Zeroed"))
        XCTAssertEqual(app.el("home.session.DEMO-0003-CCCC").label,
                       "Hoyt compound · 20 yd, May 17, 2024, Move sight Left 1.57 in, Down 2.00 in")
        XCTAssertLessThan(fresh.frame.minY, app.el("home.session.DEMO-0001-AAAA").frame.minY)

        // The ladder: the tightest of 10 groups is the 44.1 node.
        let ladder = app.el("home.ladder.DEMO-LAD-0001")
        app.scrollTo(ladder)
        XCTAssertEqual(ladder.label, "6.5 Creedmoor · Varget ladder, 10 dots · May 31, 2024, Node 44.1, 10 groups")
        XCTAssertFalse(app.el("home.howItWorks").exists)
        XCTAssertFalse(app.el("home.lockoutBanner").exists)
        XCTAssertFalse(app.alerts.firstMatch.exists, "no trust alert without queued claims")

        // The credit chip opens the store; the gear opens Settings.
        app.el("home.creditChip").tap()
        wait(app.navigationBars["Credits"])
        XCTAssertEqual(app.el("store.balance").label, "12")
        app.goBack()
        app.el("home.settings").tap()
        wait(app.navigationBars["Settings"])
        XCTAssertTrue(app.el("settings.addProfile").exists)
    }

    func testEmptyHomeShowsHowItWorks() {
        let app = launchApp(.empty, credits: 1)
        // VoiceOver reads the chip; singular for one credit.
        XCTAssertEqual(app.el("home.creditChip").label, "1 credit")
        XCTAssertEqual(app.el("home.howItWorks").label, "How it works")
        for step in ["Generate & print a target", "Shoot 3+ shots, then scan", "Dial the clicks we calculate"] {
            XCTAssertTrue(app.staticTexts[step].exists, "missing step \(step)")
        }
        XCTAssertFalse(app.el("home.sessionList").exists)
        XCTAssertFalse(app.el("home.ladderList").exists)
        XCTAssertTrue(app.el("home.newTarget").isEnabled)
    }

    func testLockoutBannerDisablesNewTargetAndActivate() {
        let app = launchApp(.lockout)
        // 3 forgeries → 6h cooldown, at the fixed UI-test clock.
        XCTAssertEqual(app.el("home.lockoutBanner").label, "Locked for 6h 0m")
        XCTAssertFalse(app.el("home.newTarget").isEnabled)
        XCTAssertFalse(app.el("home.activate").isEnabled)

        // Scanning an existing target is locked too; viewing it is not.
        app.openSession("DEMO-0001-AAAA")
        let scan = wait(app.el("session.scanButton"))
        XCTAssertEqual(scan.label, "Locked 6h 0m")
        XCTAssertFalse(scan.isEnabled)
        XCTAssertEqual(app.el("adjust.windage").label, "4")
    }

    /// The pre-existing `-SQRoute` deep link (used by the screenshot rig).
    func testLaunchRouteDeepLinksToStore() {
        let app = launchApp(route: "store")
        wait(app.navigationBars["Credits"], 20)
        XCTAssertEqual(app.el("store.balance").label, "12")
        app.goBack()
        wait(app.el("home.newTarget"))
    }
}
