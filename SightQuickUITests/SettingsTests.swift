import XCTest

/// Settings: units, sighting profiles (add/edit/select/delete + the editor's
/// rules), the DEBUG anti-abuse reset, and How it works. MillerKit's support /
/// rate / about rows open Mail, the App Store or the web and are not tapped.
@MainActor
final class SettingsTests: XCTestCase {

    private func openSettings(_ app: XCUIApplication) {
        app.el("home.settings").tap()
        wait(app.navigationBars["Settings"])
    }

    func testDefaultsUnitsAndHowItWorks() {
        let app = launchApp()
        openSettings(app)
        let row = wait(app.el("settings.profile.My Rifle"))
        XCTAssertTrue(row.label.contains("Rifle · ¼ MOA/click · 100 yd"), row.label)
        XCTAssertTrue(app.el("settings.profile.My Rifle.selected").exists)
        // Not locked → no status row, and the reset is disabled.
        XCTAssertFalse(app.el("settings.lockStatus").exists)

        // Units: Imperial (pinned for tests) → Metric, which sticks.
        let units = app.el("settings.units")
        XCTAssertEqual(units.label, "Units, Imperial (in / yd)")
        units.tap()
        wait(app.buttons["Metric (cm / m)"]).tap()
        waitFor(units, "label == 'Units, Metric (cm / m)'")
        app.goBack()
        openSettings(app)
        XCTAssertEqual(app.el("settings.units").label, "Units, Metric (cm / m)")

        let reset = app.el("settings.resetLock")
        app.scrollTo(reset)
        XCTAssertFalse(reset.isEnabled)
        let link = app.el("settings.howItWorks")
        app.scrollTo(link)
        link.tap()
        wait(app.navigationBars["How it works"])
        for title in ["Generate & print", "Shoot a group", "Scan it", "Dial it in"] {
            XCTAssertTrue(app.staticTexts[title].exists, "missing step \(title)")
        }
        app.goBack()
        wait(app.navigationBars["Settings"])
    }

    func testAddArcheryProfileSelectAndSwipeDelete() {
        let app = launchApp()
        openSettings(app)
        // The only profile can't be deleted, so no swipe action is offered.
        let rifle = app.el("settings.profile.My Rifle")
        rifle.swipeLeft()
        XCTAssertFalse(app.buttons["Delete"].waitForExistence(timeout: 2), "delete offered for the last profile")
        XCTAssertTrue(rifle.exists)

        app.el("settings.addProfile").tap()
        wait(app.navigationBars["New Profile"])
        XCTAssertTrue(app.staticTexts["OPTIC ADJUSTMENT"].exists || app.staticTexts["Optic adjustment"].exists)
        app.el("profileEditor.discipline").buttons["Archery"].tap()
        waitGone(app.el("profileEditor.clickUnit"))
        XCTAssertFalse(app.el("profileEditor.perClick").exists)
        XCTAssertFalse(app.staticTexts["OPTIC ADJUSTMENT"].exists || app.staticTexts["Optic adjustment"].exists)

        // A blank (whitespace) name can't be saved.
        let name = app.textFields["profileEditor.name"]
        XCTAssertEqual(name.value as? String, "New Profile")
        XCTAssertTrue(app.el("profileEditor.save").isEnabled)
        name.clearAndType("   ")
        waitFor(app.el("profileEditor.save"), "enabled == false")
        name.clearAndType("Hoyt")
        waitFor(app.el("profileEditor.save"), "enabled == true")
        // 100 → 105 yd with the stepper, then switch to meters.
        app.el("profileEditor.distance-Increment").tap()
        waitFor(app.el("profileEditor.distance"), "label == '105 yd'")
        app.el("profileEditor.distanceUnit").buttons["m"].tap()
        waitFor(app.el("profileEditor.distance"), "label == '105 m'")
        app.el("profileEditor.save").tap()
        waitGone(app.navigationBars["New Profile"])

        let hoyt = wait(app.el("settings.profile.Hoyt"))
        XCTAssertTrue(hoyt.label.hasPrefix("Hoyt, Archery · 105 m"), hoyt.label)
        XCTAssertTrue(app.el("settings.profile.Hoyt.selected").exists, "a new profile becomes selected")
        XCTAssertFalse(app.el("settings.profile.My Rifle.selected").exists)

        // Selecting the old one moves the checkmark back, and back again.
        app.el("settings.profile.My Rifle").tap()
        wait(app.el("settings.profile.My Rifle.selected"))
        XCTAssertFalse(app.el("settings.profile.Hoyt.selected").exists)
        hoyt.tap()
        wait(app.el("settings.profile.Hoyt.selected"))

        // Swipe-deleting the selected profile re-selects the remaining one.
        hoyt.swipeLeft()
        wait(app.buttons["Delete"]).tap()
        waitGone(hoyt)
        wait(app.el("settings.profile.My Rifle.selected"))
    }

    func testEditProfileCancelThenMil() {
        let app = launchApp()
        openSettings(app)
        // Cancel discards edits.
        app.el("settings.profile.My Rifle.edit").tap()
        wait(app.navigationBars["Edit Profile"])
        app.el("profileEditor.discipline").buttons["Pistol / Red Dot"].tap()
        app.el("profileEditor.cancel").tap()
        waitGone(app.navigationBars["Edit Profile"])
        XCTAssertTrue(app.el("settings.profile.My Rifle").label.contains("Rifle · ¼ MOA/click"))

        // MIL snaps the per-click value to 0.1.
        app.el("settings.profile.My Rifle.edit").tap()
        wait(app.navigationBars["Edit Profile"])
        let perClick = app.el("profileEditor.perClick")
        XCTAssertEqual(perClick.label, "Per click, ¼ MOA")
        app.el("profileEditor.clickUnit").buttons["MIL"].tap()
        waitFor(perClick, "label == 'Per click, 0.1 MIL'")
        app.el("profileEditor.save").tap()
        waitGone(app.navigationBars["Edit Profile"])
        waitFor(app.el("settings.profile.My Rifle"), "label CONTAINS 'Rifle · 0.1 MIL/click · 100 yd'")
        // Generate reflects the edited profile.
        app.goBack()
        app.openGenerate()
        XCTAssertEqual(app.el("generate.profileMenu").label, "My Rifle, 0.1 MIL · 100 yd")
    }

    func testResetLockClearsLockout() {
        let app = launchApp(.lockout)
        openSettings(app)
        let status = app.el("settings.lockStatus")
        app.scrollTo(status)
        XCTAssertTrue(status.label.contains("Locked 6h 0m") || (status.value as? String) == "Locked 6h 0m", status.label)
        XCTAssertTrue(app.el("settings.resetLock").isEnabled)
        app.el("settings.resetLock").tap()
        waitGone(status)
        XCTAssertFalse(app.el("settings.resetLock").isEnabled)
        app.goBack()
        wait(app.el("home.newTarget"))
        XCTAssertFalse(app.el("home.lockoutBanner").exists)
        XCTAssertTrue(app.el("home.newTarget").isEnabled)
        XCTAssertTrue(app.el("home.activate").isEnabled)
    }
}
