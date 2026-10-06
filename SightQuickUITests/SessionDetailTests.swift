import XCTest

/// Session detail (Results): the adjustment card per discipline, group stats,
/// the target card (print/share vs. range-target lock) and delete.
@MainActor
final class SessionDetailTests: XCTestCase {

    func testRifleSessionShowsClicksAndSharesPDF() {
        let app = launchApp()
        app.openSession("DEMO-0001-AAAA")
        wait(app.navigationBars["Tikka T3x .308 · 100 yd"])
        // Centroid (1.0, 0.85)" at 100 yd with ¼ MOA clicks.
        XCTAssertEqual(app.el("adjust.windage").label, "4")
        XCTAssertEqual(app.el("adjust.windage.caption").label, "Left · clicks")
        XCTAssertEqual(app.el("adjust.elevation").label, "3")
        XCTAssertEqual(app.el("adjust.elevation.caption").label, "Down · clicks")
        XCTAssertTrue(app.el("adjust.status").label.hasPrefix("Initial correction."))
        XCTAssertEqual(app.el("session.groupStat").label, "3 shots · 100 yd")
        XCTAssertTrue(app.staticTexts["0.21 MOA"].exists, "group size (extreme spread)")
        XCTAssertEqual(app.el("session.scanButton").label, "Scan Next Group")
        XCTAssertEqual(app.el("session.serial").label, "SN DEMO-000")
        app.scrollTo(app.el("session.group.1"))
        XCTAssertEqual(app.el("session.group.1").label, "3 shots")
        XCTAssertTrue(app.staticTexts["Center 1.00 in, 0.85 in · spread 0.22 in"].exists)

        // Share PDF presents the system share sheet (out-of-process content).
        let share = app.el("session.sharePDF")
        app.scrollTo(share)
        XCTAssertTrue(app.el("session.print").isHittable)
        share.tap()
        app.dismissShareSheet()
        XCTAssertTrue(app.el("session.sharePDF").isHittable)
    }

    func testPistolZeroedArcherySightMoveAndDelete() {
        let app = launchApp()
        app.openSession("DEMO-0002-BBBB")
        wait(app.navigationBars["Glock MOS red-dot · 15 yd"])
        XCTAssertEqual(app.el("adjust.zeroed").label, "Dialed In")
        XCTAssertEqual(app.el("adjust.status").label, "Your last group centered on the aim point. You're zeroed.")
        XCTAssertFalse(app.el("adjust.windage").exists)
        app.goBack()

        app.openSession("DEMO-0003-CCCC")
        wait(app.navigationBars["Hoyt compound · 20 yd"])
        XCTAssertEqual(app.el("adjust.windage").label, "1.57 in")
        XCTAssertEqual(app.el("adjust.windage.caption").label, "move Left")
        XCTAssertEqual(app.el("adjust.elevation").label, "2.00 in")
        XCTAssertEqual(app.el("adjust.elevation.caption").label, "move Down")
        XCTAssertTrue(app.staticTexts["Chase the arrow — move the sight toward the group"].exists)
        // Archery groups are linear only (no MOA).
        XCTAssertEqual(app.el("session.groupStat").label, "3 shots · 20 yd")

        // Delete → confirm → back on Home without it.
        app.el("session.delete").tap()
        wait(app.staticTexts["Delete this target?"])
        app.sheets.buttons["Delete"].firstMatch.tap()
        wait(app.el("home.newTarget"))
        waitGone(app.el("home.session.DEMO-0003-CCCC"))
        XCTAssertTrue(app.el("home.session.DEMO-0001-AAAA").exists)
    }

    func testRangeTargetHidesPrintShare() {
        let app = launchApp(.rangeTarget)
        let row = app.el("home.session.UITEST-RANGE-0001")
        XCTAssertEqual(row.label, "Range target · Acme Range, Jun 1, 2024, No shots yet")
        app.openSession("UITEST-RANGE-0001")
        wait(app.navigationBars["Range target · Acme Range"])
        app.scrollTo(app.el("session.rangeNote"))
        XCTAssertEqual(app.el("session.rangeNote").label,
                       "Range target — activated to this device. Reprinting and sharing are disabled.")
        XCTAssertFalse(app.el("session.print").exists)
        XCTAssertFalse(app.el("session.sharePDF").exists)
        XCTAssertEqual(app.el("session.scanButton").label, "Scan Your First Group")
    }
}
