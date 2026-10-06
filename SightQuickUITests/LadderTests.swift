import XCTest

/// Ladder detail (ranked groups + accuracy node), the label editor, the
/// sample ladder scan, and delete.
@MainActor
final class LadderTests: XCTestCase {

    private func openDemoLadder(_ app: XCUIApplication) {
        let row = app.el("home.ladder.DEMO-LAD-0001")
        app.scrollTo(row)
        row.tap()
        wait(app.navigationBars["6.5 Creedmoor · Varget ladder"])
    }

    func testLadderDetailRanksNode44_1() {
        let app = launchApp()
        openDemoLadder(app)
        XCTAssertEqual(app.el("ladder.nodeLabel").label, "44.1")
        XCTAssertTrue(app.staticTexts["Tightest of 10 groups fired"].exists)
        XCTAssertEqual(app.el("ladder.scanButton").label, "Re-scan Ladder")
        XCTAssertEqual(app.el("ladder.rank.1").label, "44.1")
        XCTAssertEqual(app.el("ladder.rank.1.medal").label, "🥇")
        XCTAssertEqual(app.el("ladder.rank.2").label, "44.3")   // 0.7"
        XCTAssertEqual(app.el("ladder.rank.2.medal").label, "🥈")
        XCTAssertEqual(app.el("ladder.rank.3").label, "43.5")   // 0.8"
        app.scrollTo(app.el("ladder.rank.10"))
        XCTAssertEqual(app.el("ladder.rank.10").label, "43.9")  // 1.5" — loosest
        XCTAssertEqual(app.el("ladder.rank.10.medal").label, "10.")
        XCTAssertFalse(app.el("ladder.rank.11").exists)
        XCTAssertFalse(app.el("ladder.unfired").exists, "every dot was fired")
        app.scrollTo(app.el("ladder.sharePDF"))
        XCTAssertEqual(app.el("ladder.serial").label, "SN DEMO-LAD")
        XCTAssertTrue(app.el("ladder.print").exists)

        // Share PDF → system share sheet.
        app.el("ladder.sharePDF").tap()
        app.dismissShareSheet()
        XCTAssertTrue(app.el("ladder.sharePDF").isHittable)

        // Re-scan opens the ladder scanner; Cancel comes straight back.
        app.swipeDown(); app.swipeDown()
        app.el("ladder.scanButton").tap()
        wait(app.navigationBars["Scan Ladder"])
        XCTAssertTrue(app.staticTexts["Photograph your ladder"].exists)
        app.el("ladderScan.cancel").tap()
        waitGone(app.navigationBars["Scan Ladder"])
        XCTAssertEqual(app.el("ladder.nodeLabel").label, "44.1")
    }

    func testEditLabelsThenDeleteLadder() {
        let app = launchApp()
        openDemoLadder(app)
        app.el("ladder.editLabels").tap()
        wait(app.navigationBars["Edit Labels"])
        let field = wait(app.textFields["labelEditor.field.5"])
        XCTAssertEqual(field.value as? String, "44.1")
        field.clearAndType("Node")
        app.el("labelEditor.save").tap()
        waitGone(app.navigationBars["Edit Labels"])
        waitFor(app.el("ladder.nodeLabel"), "label == 'Node'")
        XCTAssertEqual(app.el("ladder.rank.1").label, "Node")

        // Delete → confirm → Home has no ladders section left.
        app.el("ladder.delete").tap()
        wait(app.staticTexts["Delete this ladder?"])
        app.sheets.buttons["Delete"].firstMatch.tap()
        wait(app.el("home.newTarget"))
        waitGone(app.el("home.ladder.DEMO-LAD-0001"))
        XCTAssertFalse(app.el("home.ladderList").exists)
        XCTAssertTrue(app.el("home.sessionList").exists)
    }

    func testLadderSampleScanSavesGroups() {
        let app = launchApp()
        app.openGenerate()
        app.el("generate.type").buttons["Load Ladder"].tap()
        app.scrollTo(app.el("generate.generateButton"))
        app.el("generate.generateButton").tap()
        let scan = wait(app.el("ladder.scanButton"))
        XCTAssertEqual(scan.label, "Scan Ladder")
        scan.tap()
        wait(app.navigationBars["Scan Ladder"])
        XCTAssertTrue(app.el("ladderScan.camera").exists, "camera row present (not driven)")
        XCTAssertTrue(app.el("ladderScan.photo").isHittable)
        app.el("ladderScan.sample").tap()

        let header = wait(app.el("ladderReview.header"), 30)
        wait(app.navigationBars["Confirm Groups"])
        // "N shots · X of 10 dots"
        let parts = header.label.components(separatedBy: " ")
        let fired = Int(parts.count > 3 ? parts[3] : "") ?? 0
        XCTAssertTrue(header.label.hasSuffix("of 10 dots"), header.label)
        XCTAssertGreaterThan(fired, 0, "sample ladder detection assigned no groups")
        let save = app.el("ladderReview.save")
        XCTAssertEqual(save.label, "Save \(fired) Group\(fired == 1 ? "" : "s")")
        save.tap()

        waitGone(app.navigationBars["Confirm Groups"], timeout: 15)
        wait(app.navigationBars["Load ladder · My Rifle"])
        waitFor(app.el("ladder.scanButton"), "label == 'Re-scan Ladder'")
        XCTAssertTrue(app.staticTexts["Tightest of \(fired) groups fired"].exists
                      || app.staticTexts["Tightest of \(fired) group fired"].exists)
        XCTAssertTrue(app.el("ladder.rank.1").exists)
        XCTAssertEqual(app.el("ladder.unfired").exists, fired < 10)
    }
}
