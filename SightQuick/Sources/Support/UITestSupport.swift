import SwiftUI
import UIKit
import SightKit

extension View {
    /// UI-test mode turns SwiftUI transitions off (with `UIView`'s, in
    /// `UITestSupport.prepare`) so XCUITest never waits on an animation.
    /// A pass-through in Release and outside UI-test mode.
    @ViewBuilder
    func uiTestAnimationsOff() -> some View {
        #if DEBUG
        if LaunchConfig.isUITest {
            transaction { $0.disablesAnimations = true }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if DEBUG
/// The hermetic `-UITestMode` seam (DEBUG-only; compiled out of Release).
/// XCUITest launches the app with `-UITestMode -SQUITestFixtures <name>
/// [-SQUITestCredits N]`; everything here runs before / after `AppEnvironment`
/// builds its stores so a run never reads or writes the simulator's Keychain,
/// UserDefaults, StoreKit, CloudKit or network.
@MainActor
enum UITestSupport {
    /// Fixture sets (`-SQUITestFixtures`).
    enum Fixture: String {
        case demo            // 4 sessions (rifle/pistol/archery/fresh) + 1 ladder
        case empty           // nothing — the "How it works" home
        case rangeTarget     // demo + an activated vendor (range) target
        case lockout         // demo + a 6h forgery lockout at the fixed clock
        case trustWarning    // demo + a queued claim CloudKit calls a duplicate
    }

    static var fixture: Fixture { Fixture(rawValue: LaunchConfig.uiTestFixtures) ?? .demo }

    /// Runs first in `AppEnvironment.init`.
    static func prepare() {
        Keychain.memory = [:]
        UIView.setAnimationsEnabled(false)
        // Deterministic units regardless of the simulator's region.
        LaunchConfig.uiTestDefaults.set(MeasurementSystem.imperial.rawValue, forKey: "sq.units")
    }

    /// Trust layer with a stub verifier and no network monitor: the lazy
    /// CKContainer is never created.
    static func makeCloudTrust() -> CloudKitTrust {
        let verdict: CloudKitTrust.Verdict = fixture == .trustWarning ? .duplicate : .ok
        return CloudKitTrust(defaults: LaunchConfig.uiTestDefaults,
                             verifier: UITestVerifier(verdict: verdict), startMonitor: false)
    }

    /// Seeds the in-memory stores for the chosen fixture.
    static func seed(_ env: AppEnvironment) {
        env.ledger.seed(balance: LaunchConfig.uiTestCredits ?? 12)
        let f = fixture
        guard f != .empty else { return }
        var sessions = DemoData.sessions() + [freshSession()]
        if f == .rangeTarget { sessions.append(rangeSession()) }
        env.sessions.seed(sessions)
        env.ladders.seed([LadderDemo.session()])
        switch f {
        case .lockout:
            // 1st = warning, 2nd = 1h, 3rd = 6h → "Locked for 6h 0m".
            for _ in 0..<3 { env.forgeryGuard.recordForgery() }
        case .trustWarning:
            env.cloudTrust.enqueue(serial: "UITEST-DUP-0001", vendorID: "uitest")
        default:
            break
        }
    }

    /// A generated target with no groups yet (newest, so it sorts first).
    static func freshSession() -> ZeroingSession {
        ZeroingSession(
            serial: "UITEST-FRESH-0001", paperSize: .letter,
            createdAt: Date(timeIntervalSince1970: 1_717_250_000),
            profile: Profile(name: "Savage 110", discipline: .rifle, clickUnit: .moa,
                             clickValue: 0.25, distanceValue: 100, distanceUnit: .yards))
    }

    /// An activated range (vendor) target — reprint/share disabled.
    static func rangeSession() -> ZeroingSession {
        ZeroingSession(
            serial: "UITEST-RANGE-0001", paperSize: .letter,
            createdAt: Date(timeIntervalSince1970: 1_717_260_000),
            profile: Profile(name: "My Rifle"), title: "Range target · Acme Range",
            origin: .vendor, vendorID: "Acme Range")
    }
}

/// Stub CloudKit verdict source for UI tests.
@MainActor
final class UITestVerifier: ClaimVerifier {
    let verdict: CloudKitTrust.Verdict
    init(verdict: CloudKitTrust.Verdict) { self.verdict = verdict }
    func verifyAndClaim(serial: String, vendorID: String?) async -> CloudKitTrust.Verdict { verdict }
    func recordAbuse(serial: String, vendorID: String?, reason: String) async {}
}
#endif
