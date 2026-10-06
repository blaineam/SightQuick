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

    /// Taps the top-left back button of the current navigation bar.
    func goBack() {
        navigationBars.buttons.element(boundBy: 0).tap()
    }

    /// Waits for the system share sheet, then drags it closed. Its content is
    /// remote (no accessible Close button), so it's dismissed by a drag.
    func dismissShareSheet() {
        let sheet = otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 15), "share sheet never appeared")
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            .press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)))
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "share sheet didn't close")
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
