import XCTest

/// New Target (Generate): cost rules, paper/profile menus, ladder options and
/// the label editor, and the two generate flows end to end.
@MainActor
final class GenerateTests: XCTestCase {

    func testZeroTargetDefaultsAndMenus() {
        let app = launchApp()
        app.openGenerate()
        XCTAssertTrue(app.el("generate.preview").exists)
        XCTAssertTrue(app.el("generate.type").buttons["Zero"].isSelected)
        XCTAssertEqual(app.el("generate.paperMenu").label, "US Letter, 8.5 × 11 in")
        XCTAssertEqual(app.el("generate.profileMenu").label, "My Rifle, 0.25 MOA · 100 yd")
        XCTAssertTrue(app.el("generate.gridNote").label.hasPrefix("No grid is printed"))
        XCTAssertEqual(app.el("generate.costText").label, "Uses 1 credit")
        XCTAssertEqual(app.el("generate.balanceText").label, "Balance: 12")
        XCTAssertEqual(app.el("generate.generateButton").label, "Generate Target")
        XCTAssertTrue(app.el("generate.generateButton").isEnabled)

        // Paper: a large-format size adds the print-shop note…
        XCTAssertFalse(app.el("generate.largeFormatNote").exists)
        app.el("generate.paperMenu").tap()
        wait(app.buttons["ARCH D · 24 × 36 in"]).tap()
        waitFor(app.el("generate.paperMenu"), "label == %@", "ARCH D, 24 × 36 in")
        XCTAssertEqual(app.el("generate.largeFormatNote").label, "Take the PDF to a print shop for this size.")
        // …and a home-printer size removes it.
        app.el("generate.paperMenu").tap()
        wait(app.buttons["A4 · 210 × 297 mm"]).tap()
        waitFor(app.el("generate.paperMenu"), "label == %@", "A4, 210 × 297 mm")
        waitGone(app.el("generate.largeFormatNote"))

        // Profile menu → Manage profiles… pushes Settings; back returns here.
        app.el("generate.profileMenu").tap()
        wait(app.buttons["Manage profiles…"]).tap()
        wait(app.navigationBars["Settings"])
        app.goBack()
        wait(app.navigationBars["New Target"])
        XCTAssertEqual(app.el("generate.profileMenu").label, "My Rifle, 0.25 MOA · 100 yd")
        XCTAssertEqual(app.el("generate.paperMenu").label, "A4, 210 × 297 mm")
    }

    func testFreeTargetTitleAtBalanceOne() {
        let app = launchApp(.empty, credits: 1)
        app.openGenerate()
        XCTAssertEqual(app.el("generate.generateButton").label, "Generate Free Target")
        // A ladder costs 2, so one credit can't cover it.
        app.el("generate.type").buttons["Load Ladder"].tap()
        waitFor(app.el("generate.costText"), "label == %@", "Needs 2 credits")
        XCTAssertEqual(app.el("generate.generateButton").label, "Generate Ladder (2 credits)")
        XCTAssertFalse(app.el("generate.generateButton").isEnabled)
        XCTAssertTrue(app.el("generate.buyCredits").exists)
    }

    func testOutOfCreditsShowsBuyCredits() {
        let app = launchApp(.empty, credits: 0)
        app.openGenerate()
        XCTAssertEqual(app.el("generate.costText").label, "You're out of credits")
        XCTAssertFalse(app.el("generate.balanceText").exists)
        XCTAssertFalse(app.el("generate.generateButton").isEnabled)
        app.el("generate.buyCredits").tap()
        wait(app.navigationBars["Credits"])
        XCTAssertEqual(app.el("store.balance").label, "0")
        XCTAssertEqual(app.el("store.balanceCaption").label, "credits remaining")
        // Buy a pack, come back: Generate is unblocked.
        app.el("store.pack.1.buy").tap()
        waitFor(app.el("store.balance"), "label == '1'")
        app.goBack()
        waitFor(app.el("generate.generateButton"), "label == 'Generate Free Target'")
        XCTAssertTrue(app.el("generate.generateButton").isEnabled)
        XCTAssertEqual(app.el("generate.balanceText").label, "Balance: 1")
    }

    func testLadderOptionsAndLabelEditor() {
        let app = launchApp()
        app.openGenerate()
        app.el("generate.type").buttons["Load Ladder"].tap()
        waitFor(app.el("generate.costText"), "label == 'Uses 2 credits'")
        XCTAssertEqual(app.el("generate.generateButton").label, "Generate Ladder (2 credits)")
        XCTAssertFalse(app.el("generate.gridNote").exists)
        XCTAssertTrue(app.el("generate.ladderDots").buttons["10 dots (2×5)"].isSelected)
        XCTAssertEqual(app.el("generate.labelsText").label, "Labels: 43.0, 43.2, 43.4, 43.6 …")

        // +0.1 start charge shifts every auto label.
        app.el("generate.chargeStart-Increment").tap()
        waitFor(app.el("generate.labelsText"), "label == %@", "Labels: 43.1, 43.3, 43.5, 43.7 …")
        XCTAssertEqual(app.el("generate.chargeStart").label, "Start charge: 43.1")
        // +0.1 step: 0.2 → 0.3.
        app.el("generate.chargeStep-Increment").tap()
        waitFor(app.el("generate.labelsText"), "label == %@", "Labels: 43.1, 43.4, 43.7, 44.0 …")
        XCTAssertEqual(app.el("generate.chargeStep").label, "Step: +0.3")
        // 6 dots.
        app.el("generate.ladderDots").buttons["6 dots (2×3)"].tap()
        XCTAssertTrue(app.el("generate.ladderDots").buttons["6 dots (2×3)"].isSelected)
        XCTAssertEqual(app.el("generate.labelsText").label, "Labels: 43.1, 43.4, 43.7, 44.0 …")

        // Label editor: one field per dot, seeded from the auto fill.
        app.el("generate.editLabels").tap()
        wait(app.navigationBars["Edit Labels"])
        let field = wait(app.textFields["labelEditor.field.0"])
        XCTAssertEqual(field.value as? String, "43.1")
        XCTAssertTrue(app.textFields["labelEditor.field.5"].exists)
        XCTAssertFalse(app.textFields["labelEditor.field.6"].exists)
        field.clearAndType("H4350")
        app.el("labelEditor.save").tap()
        waitFor(app.el("generate.labelsText"), "label == %@", "Custom: H4350, 43.4, 43.7, 44.0 …")
        XCTAssertTrue(app.staticTexts["Manual labels — charge stepper changes will reset them."].exists)
        // Cancel leaves the labels alone.
        app.el("generate.editLabels").tap()
        wait(app.el("labelEditor.cancel")).tap()
        waitGone(app.navigationBars["Edit Labels"])
        XCTAssertEqual(app.el("generate.labelsText").label, "Custom: H4350, 43.4, 43.7, 44.0 …")
        // A stepper change resets to the auto fill.
        app.el("generate.chargeStart-Decrement").tap()
        waitFor(app.el("generate.labelsText"), "label == %@", "Labels: 43.0, 43.3, 43.6, 43.9 …")
        XCTAssertFalse(app.staticTexts["Manual labels — charge stepper changes will reset them."].exists)
    }

    func testGenerateZeroThenLadderSpendsCredits() {
        let app = launchApp()
        app.openGenerate()
        app.scrollTo(app.el("generate.generateButton"))
        app.el("generate.generateButton").tap()
        // Lands on the new session (Generate is popped, not left underneath).
        wait(app.navigationBars["My Rifle · 100 yd"])
        XCTAssertEqual(app.el("session.scanButton").label, "Scan Your First Group")
        XCTAssertEqual(app.el("adjust.empty").label, "Ready to zero")
        XCTAssertEqual(app.navigationBars.buttons["BackButton"].label, "SightQuick")
        app.goBack()
        waitFor(app.el("home.creditChip"), "label == '11 credits'")
        let sessions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.session.' AND label BEGINSWITH 'My Rifle · 100 yd'"))
        XCTAssertEqual(sessions.count, 1)

        // A ladder costs 2 more.
        app.openGenerate()
        app.el("generate.type").buttons["Load Ladder"].tap()
        app.scrollTo(app.el("generate.generateButton"))
        app.el("generate.generateButton").tap()
        wait(app.navigationBars["Load ladder · My Rifle"])
        XCTAssertEqual(app.el("ladder.scanButton").label, "Scan Ladder")
        XCTAssertFalse(app.el("ladder.nodeCard").exists)
        XCTAssertFalse(app.el("ladder.ranked").exists)
        XCTAssertEqual(app.el("ladder.unfired").label,
                       "43.0 · 43.2 · 43.4 · 43.6 · 43.8 · 44.0 · 44.2 · 44.4 · 44.6 · 44.8")
        XCTAssertEqual(app.navigationBars.buttons["BackButton"].label, "SightQuick")
        app.goBack()
        waitFor(app.el("home.creditChip"), "label == '9 credits'")
        let ladders = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.ladder.'"))
        XCTAssertEqual(ladders.count, 2)
    }
}

extension XCUIElement {
    /// Replaces a text field's contents (taps at the trailing edge so the
    /// caret lands after the last character, then deletes and types).
    func clearAndType(_ text: String) {
        coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let current = (value as? String) ?? ""
        if !current.isEmpty {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}
