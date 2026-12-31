import XCTest

// SightQuick XCUITest suite.
//
// Every test launches the app in the hermetic `-UITestMode` (DEBUG-only; see
// SightQuick/Sources/Support/UITestSupport.swift): an in-memory Keychain, a
// throwaway UserDefaults suite, unpersisted session/ladder stores seeded from a
// named fixture, no StoreKit (static packs + an in-memory purchase stub), no
// CloudKit (stub verifier, no network monitor), a fixed lockout clock, and
// animations off. Nothing a test does survives to the next launch.
//
// Not covered here (by design — not deterministic in a simulator):
//   • the live camera / VisionKit DocumentScanner / DataScanner QR scanner —
//     the rows are asserted present but never tapped;
//   • PhotosPicker — out-of-process system UI with non-deterministic content
//     (only the "Choose a Photo" row is asserted present and hittable);
//   • UIPrintInteractionController — the Print button is asserted present only.
// The manual corner stage (normally reached only from a camera capture) is
// reached with the DEBUG hook `-SQUITestManualAlign`.

/// Fixture sets understood by the app's `-SQUITestFixtures`.
enum Fixture: String {
    case demo, empty, rangeTarget, lockout, trustWarning
}

@MainActor
extension XCTestCase {
    /// Launches a fresh app in UI-test mode and waits for Home to be usable.
    @discardableResult
    func launchApp(_ fixture: Fixture = .demo, credits: Int? = nil, route: String = "none",
                   extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        var args = ["-UITestMode", "-SQUITestFixtures", fixture.rawValue,
                    // Neutralize any screenshot-rig defaults left on the simulator.
                    "-SQDemo", "NO", "-SQRoute", route,
                    "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if let credits { args += ["-SQUITestCredits", String(credits)] }
        app.launchArguments = args + extra
        // Fixture dates sit near midnight UTC (the ladder's is 2024-06-01
        // 00:00Z), so the labels the tests assert ("May 31, 2024") depend on the
        // time zone; pin it instead of inheriting the host Mac's.
        app.launchEnvironment["TZ"] = "America/Los_Angeles"
        app.launch()
        if route == "none" && fixture != .trustWarning { // that one opens on an alert
            // The launch zoom can leave Home un-hittable for a beat.
            waitFor(app.el("home.newTarget"), "exists == true AND hittable == true", timeout: 20)
        }
        return app
    }

    /// Waits until `element` exists, failing with a readable message.
    @discardableResult
    func wait(_ element: XCUIElement, _ timeout: TimeInterval = 10,
              file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout),
                      "timed out waiting for \(element)", file: file, line: line)
        return element
    }

    /// Waits for a predicate on an element (label/value/enabled changes).
    func waitFor(_ element: XCUIElement, _ format: String, _ args: CVarArg..., timeout: TimeInterval = 10,
                 file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: format, argumentArray: args)
        let exp = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [exp], timeout: timeout)
        XCTAssertEqual(result, .completed,
                       "\(element) never satisfied \(predicate) (label: \(element.exists ? element.label : "<missing>"))",
                       file: file, line: line)
    }

    /// Waits for an element to disappear.
    func waitGone(_ element: XCUIElement, timeout: TimeInterval = 10,
                  file: StaticString = #filePath, line: UInt = #line) {
        waitFor(element, "exists == false", timeout: timeout, file: file, line: line)
    }
}

@MainActor
extension XCUIApplication {
    /// Any element by accessibility identifier.
    func el(_ id: String) -> XCUIElement { descendants(matching: .any)[id] }

    /// Scrolls the main scroll view until `element` is hittable (bounded).
    func scrollTo(_ element: XCUIElement, maxSwipes: Int = 8) {
        var n = 0
        while !(element.exists && element.isHittable) && n < maxSwipes {
            swipeUp()
            n += 1
        }
    }

    /// The plans screen is up and says how many credits are left, next to the target packs.
    func assertOnPlans(balance: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(el("SuiteShowcaseHeadline").waitForExistence(timeout: 20), "plans screen", file: file, line: line)
        let left = staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", balance + ".")).firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 10), balance, file: file, line: line)
    }

    /// On the plans screen, `scrollTo` is not enough: a card under the pinned bottom panel still counts as hittable, and a
    /// tap at its middle lands on the panel. Swipes until the card's middle is above the panel.
    func scrollAbovePanel(_ element: XCUIElement, maxSwipes: Int = 6) {
        scrollTo(element)
        let tile = buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'SuiteOffer.'")).firstMatch
        var n = 0
        while tile.exists, element.frame.midY >= tile.frame.minY - 8, n < maxSwipes {
            swipeUp()
            n += 1
        }
    }

    /// Taps the top-left back button of the current navigation bar.
    func goBack() {
        navigationBars.buttons.element(boundBy: 0).tap()
    }

    /// Waits for the system share sheet, then closes it with its own Close
    /// button (`header.closeButton`, exposed through the remote container once
    /// the PDF preview header has loaded). A blind screen drag was flaky: one
    /// that lands while the sheet is still presenting is ignored by UIKit.
    func dismissShareSheet(file: StaticString = #filePath, line: UInt = #line) {
        let sheet = otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 15), "share sheet never appeared", file: file, line: line)
        let close = sheet.buttons["header.closeButton"]
        XCTAssertTrue(close.waitForExistence(timeout: 15), "share sheet has no Close button", file: file, line: line)
        let caption = sheet.otherElements["LP.CaptionBar.BottomCaption"]
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "share-sheet"; shot.lifetime = .keepAlways
        XCTContext.runActivity(named: "share sheet") { $0.add(shot) }
        // The caption fills in after the sheet is up (a slow machine read it empty once): wait for it.
        let pdf = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH %@", "PDF Document"), object: caption)
        _ = XCTWaiter().wait(for: [pdf], timeout: 10)
        XCTAssertTrue(caption.label.hasPrefix("PDF Document"),
                      "share sheet isn't sharing a PDF (caption: '\(caption.label)', exists: \(caption.exists))", file: file, line: line)
        close.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "share sheet didn't close", file: file, line: line)
    }

    /// Opens the Generate (New Target) screen from Home.
    func openGenerate() {
        el("home.newTarget").tap()
        XCTAssertTrue(navigationBars["New Target"].waitForExistence(timeout: 10))
    }

    /// Opens a Home session row by its serial.
    func openSession(_ serial: String) {
        let row = el("home.session.\(serial)")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        scrollTo(row)
        row.tap()
    }
}
