import StoreKitTest
import XCTest

/// Miller Suite and Ultimate on the plans screen, against the test plans in Suite.storekit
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
        wait(app.el("SuiteShowcaseHeadline"), 30)

        for (tier, plans) in [("suite", [("suite.monthly", "$14.99"), ("suite.yearly", "$119.99")]),
                              ("ultimate", [("ultimate.monthly", "$17.99"), ("ultimate.yearly", "$149.99"),
                                            ("ultimate.lifetime", "$499.99")])] {
            let card = wait(app.el("SuiteBundle.\(tier)"), 30)
            app.scrollAbovePanel(card)
            card.tap()
            for (id, price) in plans {
                let tile = wait(app.el("SuiteOffer.com.blainemiller.SightQuick.suite.\(id)"), 30)
                XCTAssertTrue(tile.label.contains(price), "\(id): \(tile.label)")
            }
            XCTAssertTrue(app.el("SuiteShowcaseBuy").exists)

            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "plans-\(tier)"
            shot.lifetime = .keepAlways
            add(shot)
        }

        for id in ["SuiteShowcaseRestore", "SuiteRedeemOfferCode", "SuiteShowcaseTerms", "SuiteShowcasePrivacy"] {
            XCTAssertTrue(app.el(id).exists, id)
        }
        let note = app.el("SuiteSupportNote")
        app.scrollTo(note)
        XCTAssertTrue(note.exists)
    }

    /// Settings' "Miller Suite" row opens the same screen on the Suite's plans.
    func testSettingsOpensOnTheSuitePlans() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Suite", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()

        let app = launchApp(route: "settings", extra: ["-SQUITestStoreKit"])
        let row = app.el("settings.suite")
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        app.scrollTo(row)
        row.tap()
        let yearly = wait(app.el("SuiteOffer.com.blainemiller.SightQuick.suite.suite.yearly"), 30)
        XCTAssertTrue(yearly.isSelected)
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
        wait(app.el("SuiteShowcaseHeadline"))
        XCTAssertFalse(app.el("SuiteBundle.suite").exists)
        XCTAssertFalse(app.el("SuiteBundle.ultimate").exists)
    }
}
