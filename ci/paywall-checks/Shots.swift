
/// Capture-only: one App Review picture per plan, showing that plan chosen.
@MainActor
final class ReviewShots: XCTestCase {
    func testPlans() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Suite", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        let dir = try XCTUnwrap(ProcessInfo.processInfo.environment["SHOTS_DIR"])

        let app = launchApp(extra: ["-SQUITestStoreKit"])
        wait(app.el("SuitePlansButton"), 30)
        for (mode, look) in [("light", XCUIDevice.Appearance.light), ("dark", .dark)] {
            XCUIDevice.shared.appearance = look
            sleep(2)
            try XCUIScreen.main.screenshot().pngRepresentation
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("gem-free-\(mode).png"))
        }
        XCUIDevice.shared.appearance = .light
        app.el("home.creditChip").tap()
        wait(app.el("SuiteShowcaseHeadline"), 30)
        sleep(3)
        // The target packs as this screen offers them: the App Review picture for each pack.
        for count in [1, 5, 20] {
            try XCUIScreen.main.screenshot().pngRepresentation
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("com.blainemiller.SightQuick.credits\(count).png"))
        }
        for (tier, plans) in [("suite", ["suite.monthly", "suite.yearly"]),
                              ("ultimate", ["ultimate.monthly", "ultimate.yearly", "ultimate.lifetime"])] {
            let card = wait(app.el("SuiteBundle.\(tier)"), 30)
            app.scrollAbovePanel(card)
            card.tap()
            for plan in plans {
                let id = "com.blainemiller.SightQuick.suite.\(plan)"
                let tile = wait(app.el("SuiteOffer.\(id)"), 30)
                app.scrollTo(tile)
                tile.tap()
                sleep(2)
                try XCUIScreen.main.screenshot().pngRepresentation
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(id).png"))
            }
        }
        // The gem once something is owned: a gray outline in the same place.
        app.terminate()
        let owner = launchApp(extra: ["-SQUITestMember"])
        wait(owner.el("SuitePlansButton"), 30)
        sleep(3)
        for (mode, look) in [("light", XCUIDevice.Appearance.light), ("dark", .dark)] {
            XCUIDevice.shared.appearance = look
            sleep(2)
            try XCUIScreen.main.screenshot().pngRepresentation
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("gem-owned-\(mode).png"))
        }
        XCUIDevice.shared.appearance = .light
    }
}
