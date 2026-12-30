import StoreKitTest
import XCTest

/// The Miller Suite screen, against the test plans in Suite.storekit
/// (`-SQUITestStoreKit` lets UI-test mode reach StoreKit for the plans only).
@MainActor
final class SuiteTests: XCTestCase {

    func testSuiteScreenShowsAllPlans() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Suite", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true

        let app = launchApp(extra: ["-SQUITestStoreKit"])
        app.el("home.creditChip").tap()
        let entry = wait(app.el("store.suite"), 30)
        app.scrollTo(entry)
        entry.tap()
        wait(app.navigationBars["Miller Suite"])

        let plans = [("suite.monthly", "$14.99"), ("suite.yearly", "$119.99"),
                     ("ultimate.monthly", "$17.99"), ("ultimate.yearly", "$149.99"),
                     ("ultimate.lifetime", "$499.99")]
        for (id, price) in plans {
            let row = wait(app.el("suite.plan.\(id)"), 30)
            XCTAssertTrue(row.label.contains(price), "\(id): \(row.label)")
        }
        XCTAssertTrue(app.el("suite.buy").exists)

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "suite-plans"
        shot.lifetime = .keepAlways
        add(shot)

        for id in ["suite.restore", "suite.redeem", "suite.supportNote", "suite.terms", "suite.privacy"] {
            XCTAssertTrue(app.el(id).exists, id)
        }
    }

    func testMemberGeneratesWithoutSpendingCredits() {
        let app = launchApp(credits: 0, extra: ["-SQUITestMember"])
        waitFor(app.el("home.creditChip"), "label == 'Unlimited targets'")
        app.openGenerate()
        XCTAssertEqual(wait(app.el("generate.costText")).label, "Included with your membership")
        let generate = app.el("generate.generateButton")
        app.scrollTo(generate)
        XCTAssertTrue(generate.isEnabled)
        generate.tap()
        waitGone(app.navigationBars["New Target"])
    }

    func testNothingToSellHidesTheEntry() {
        let app = launchApp()
        app.el("home.creditChip").tap()
        wait(app.navigationBars["Credits"])
        XCTAssertFalse(app.el("store.suite").exists)
    }
}
