import StoreKitTest
import XCTest

/// Capture-only: the released build makes real data (a bought pack and one target) for the new build to open over.
@MainActor
final class UpgradeSeed: XCTestCase {
    func testSeed() async throws {
        continueAfterFailure = false
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Upgrade", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        _ = try await session.buyProduct(identifier: "com.blainemiller.SightQuick.credits5")

        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let chip = app.descendants(matching: .any)["home.creditChip"]
        XCTAssertTrue(chip.waitForExistence(timeout: 30))
        await fulfillment(of: [expectation(for: NSPredicate(format: "label == '6 credits'"), evaluatedWith: chip)], timeout: 30)

        app.descendants(matching: .any)["home.newTarget"].tap()
        let generate = app.descendants(matching: .any)["generate.generateButton"]
        XCTAssertTrue(generate.waitForExistence(timeout: 10))
        for _ in 0..<6 where !generate.isHittable { app.swipeUp() }
        generate.tap()
        await fulfillment(of: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.navigationBars["New Target"])], timeout: 60)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.lifetime = .keepAlways; add(shot)
        sleep(5)
        app.terminate()
    }
}
