
/// Capture-only: this build opened over the released build's data.
@MainActor
final class UpgradeVerify: XCTestCase {
    func testVerify() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let chip = app.descendants(matching: .any)["home.creditChip"]
        XCTAssertTrue(chip.waitForExistence(timeout: 30))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Allow"].exists { springboard.buttons["Allow"].tap() }
        XCTAssertEqual(chip.label, "5 credits", "bought and free credits kept, one spent")
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'home.session.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the target made before the update")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "upgraded"; shot.lifetime = .keepAlways; add(shot)
    }
}
