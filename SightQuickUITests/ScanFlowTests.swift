import XCTest

/// Scan Target → Confirm Shots (and the manual corner stage), driven by the
/// bundled sample photo: real Vision detection on a deterministic image.
@MainActor
final class ScanFlowTests: XCTestCase {

    /// Opens Scan for the fresh (no-groups) target.
    private func openScan(_ app: XCUIApplication) {
        app.openSession("UITEST-FRESH-0001")
        let scan = wait(app.el("session.scanButton"))
        XCTAssertEqual(scan.label, "Scan Your First Group")
        scan.tap()
        wait(app.navigationBars["Scan Target"])
    }

    /// Runs the sample through detection; returns the detected shot count.
    private func detectSample(_ app: XCUIApplication) -> Int {
        app.el("scan.sample").tap()
        let header = wait(app.el("review.header"), 30)
        wait(app.navigationBars["Confirm Shots"])
        return shotCount(header)
    }

    private func shotCount(_ header: XCUIElement) -> Int {
        // "N shot(s) detected"
        Int(header.label.split(separator: " ").first ?? "") ?? -1
    }

    func testScanOptionsAndCancel() {
        let app = launchApp()
        openScan(app)
        XCTAssertTrue(app.staticTexts["Photograph your target"].exists)
        // Camera rows are present but not driven (no deterministic camera).
        XCTAssertEqual(app.el("scan.camera").label, "Scan with Camera, One photo — corners detected automatically.")
        XCTAssertEqual(app.el("scan.manual").label, "Align Corners by Hand, Manual override if auto-detect struggles.")
        XCTAssertTrue(app.el("scan.photo").isEnabled)
        XCTAssertTrue(app.el("scan.photo").isHittable)
        XCTAssertTrue(app.el("scan.sample").isEnabled)
        app.el("scan.cancel").tap()
        waitGone(app.navigationBars["Scan Target"])
        XCTAssertEqual(app.el("session.scanButton").label, "Scan Your First Group")
    }

    func testSampleScanDetectsAndConfirmAddsGroup() {
        let app = launchApp()
        openScan(app)
        let n = detectSample(app)
        XCTAssertGreaterThan(n, 0, "sample detection found no shots")
        let header = app.el("review.header")
        XCTAssertEqual(header.label, "\(n) shot\(n == 1 ? "" : "s") detected")
        XCTAssertEqual(app.el("review.gridLabel").label, "0.25 MOA grid · 100 yd · virtual grid")
        XCTAssertEqual(app.el("review.confirm").label, "Confirm \(n) Shot\(n == 1 ? "" : "s")")

        app.el("review.addShot").tap()
        waitFor(header, "label == %@", "\(n + 1) shots detected")
        XCTAssertTrue(app.el("review.delete").exists, "the added shot is selected")
        app.el("review.confirm").tap()

        // Back on the session with one group of N+1 shots.
        waitGone(app.navigationBars["Confirm Shots"], timeout: 15)
        wait(app.navigationBars["Savage 110 · 100 yd"])
        waitFor(app.el("session.scanButton"), "label == 'Scan Next Group'")
        XCTAssertEqual(app.el("session.groupStat").label, "\(n + 1) shots · 100 yd")
        XCTAssertFalse(app.el("adjust.empty").exists)
        app.scrollTo(app.el("session.group.1"))
        XCTAssertEqual(app.el("session.group.1").label, "\(n + 1) shots")
    }

    func testReviewEditingAndGridMenu() {
        let app = launchApp()
        openScan(app)
        let n = detectSample(app)
        let header = app.el("review.header")
        let detected = { (k: Int) in "\(k) shot\(k == 1 ? "" : "s") detected" }

        // Virtual grid: profile default, a MIL grid, then none.
        let grid = app.el("review.gridLabel")
        XCTAssertEqual(grid.label, "0.25 MOA grid · 100 yd · virtual grid")
        app.el("review.gridMenu").tap()
        wait(app.buttons["1 mil"]).tap()
        waitFor(grid, "label == %@", "1 mil grid · 100 yd · virtual grid")
        app.el("review.gridMenu").tap()
        wait(app.buttons["No grid"]).tap()
        waitGone(grid)

        // Tapping the photo adds a (selected) shot; trash removes it.
        let canvas = wait(app.images["review.canvas"].firstMatch)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)).tap()
        waitFor(header, "label == %@", detected(n + 1))
        XCTAssertFalse(app.el("review.gridMenu").exists, "selection swaps the grid menu for trash")
        app.el("review.delete").tap()
        waitFor(header, "label == %@", detected(n))
        wait(app.el("review.gridMenu"))
        XCTAssertFalse(app.el("review.delete").exists)

        // "Add shot" drops one at the aim point, also selected.
        app.el("review.addShot").tap()
        waitFor(header, "label == %@", detected(n + 1))
        XCTAssertEqual(app.el("review.confirm").label, "Confirm \(n + 1) Shots")
        app.el("review.delete").tap()
        waitFor(header, "label == %@", detected(n))

        // Back (without confirming) returns to Scan Target; nothing saved.
        app.goBack()
        wait(app.navigationBars["Scan Target"])
        app.el("scan.cancel").tap()
        waitFor(app.el("session.scanButton"), "label == 'Scan Your First Group'")
    }

    /// The manual corner stage is only reachable from a camera capture; the
    /// DEBUG hook routes the sample there instead.
    func testManualAlignStage() {
        let app = launchApp(extra: ["-SQUITestManualAlign"])
        openScan(app)
        app.el("scan.sample").tap()
        wait(app.navigationBars["Line Up the Target"])
        XCTAssertTrue(app.staticTexts["Drag the four corners onto the target's black border."].exists)
        XCTAssertTrue(app.el("persp.auto").exists)
        app.el("persp.cancel").tap()
        waitGone(app.navigationBars["Line Up the Target"])
        wait(app.navigationBars["Scan Target"])

        app.el("scan.sample").tap()
        wait(app.navigationBars["Line Up the Target"])
        app.el("persp.auto").tap()
        XCTAssertEqual(app.el("persp.confirm").label, "Use This Frame")
        app.el("persp.confirm").tap()
        let header = wait(app.el("review.header"), 30)
        wait(app.navigationBars["Confirm Shots"])
        XCTAssertTrue(header.label.hasSuffix("detected"))
    }
}
