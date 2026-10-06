import Foundation

/// Reads launch arguments used by the screenshot pipeline to seed deterministic
/// demo state and deep-link into a screen. No PII is ever shown in demo mode.
enum LaunchConfig {
    /// `-SQDemo 1` seeds demo sessions + a healthy credit balance.
    /// DEBUG-only: launch arguments can be injected into a production app from
    /// any Mac with Developer Mode (devicectl), so honoring this in Release
    /// would hand out free credits and demo state to anyone with a cable.
    static var isDemo: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "SQDemo")
            || ProcessInfo.processInfo.arguments.contains("-SQDemoOn")
        #else
        false
        #endif
    }

    /// `-SQRoute generate|store|settings|session` deep-links on launch.
    static var route: String? {
        UserDefaults.standard.string(forKey: "SQRoute")
    }

    static var demoCredits: Int {
        let v = UserDefaults.standard.integer(forKey: "SQDemoCredits")
        return v > 0 ? v : 12
    }

    /// `-UITestMode`: the hermetic XCUITest mode (SightQuickUITests). In-memory
    /// Keychain, a throwaway UserDefaults suite, unpersisted stores seeded from
    /// fixtures, no StoreKit/CloudKit/network, animations off. Separate from
    /// `isDemo` (the screenshot rig), whose behaviour it leaves untouched.
    /// DEBUG-only for the same reason as `isDemo`.
    static var isUITest: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-UITestMode")
        #else
        false
        #endif
    }

    /// Where the stores keep their UserDefaults state: `.standard`, or the
    /// throwaway UI-test suite. Always `.standard` in Release.
    static var appDefaults: UserDefaults {
        #if DEBUG
        if isUITest { return uiTestDefaults }
        #endif
        return .standard
    }
}

#if DEBUG
/// UI-test knobs. Every one is read only when `isUITest` is true.
extension LaunchConfig {
    /// `-SQUITestFixtures demo|empty|lowCredits|rangeTarget|lockout|trustWarning`.
    static var uiTestFixtures: String {
        UserDefaults.standard.string(forKey: "SQUITestFixtures") ?? "demo"
    }

    /// `-SQUITestCredits N` (0 allowed). nil = the fixture's default.
    static var uiTestCredits: Int? {
        guard UserDefaults.standard.object(forKey: "SQUITestCredits") != nil else { return nil }
        return UserDefaults.standard.integer(forKey: "SQUITestCredits")
    }

    /// `-SQUITestManualAlign`: Scan's "Try a Sample" opens the manual corner
    /// stage (only reachable from a real camera capture otherwise).
    static var uiTestManualAlign: Bool {
        isUITest && ProcessInfo.processInfo.arguments.contains("-SQUITestManualAlign")
    }

    /// `-SQUITestActivateImage target`: Activate's "Try a Sample" feeds the
    /// plain zeroing sample (no vendor QR) to reach "Not a Range Target".
    static var uiTestActivateImage: String? {
        isUITest ? UserDefaults.standard.string(forKey: "SQUITestActivateImage") : nil
    }

    /// `-SQUITestVendorToken <token>`: the bundled vendor sample's QR token,
    /// used only when Vision can't read the sample (iOS 27 simulator).
    static var uiTestVendorToken: String? {
        isUITest ? UserDefaults.standard.string(forKey: "SQUITestVendorToken") : nil
    }

    /// Fixed clock for the lockout fixture, so "Locked for …" is deterministic.
    static let uiTestNow = Date(timeIntervalSince1970: 1_717_300_000)

    /// Throwaway defaults suite, wiped on first use each launch.
    nonisolated(unsafe) static let uiTestDefaults: UserDefaults = {
        let name = "SightQuickUITest"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }()
}
#endif
