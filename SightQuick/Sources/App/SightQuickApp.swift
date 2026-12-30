import SwiftUI
import MillerKit

/// Owns the app's long-lived stores and seeds demo state for screenshots.
@MainActor
@Observable
final class AppEnvironment {
    let ledger: CreditLedger
    let store: CreditStore
    let membership: Membership
    let sessions: SessionStore
    let ladders: LadderStore
    let profiles: ProfileStore
    let settings: AppSettings
    let vendorLedger: VendorLedger
    let forgeryGuard: ForgeryGuard
    let cloudTrust: CloudKitTrust
    let router = Router()

    init() {
        #if DEBUG
        // UI tests: swap the Keychain for an in-memory dictionary BEFORE any
        // store reads it, so XCUITest never touches the simulator's ledger.
        if LaunchConfig.isUITest { UITestSupport.prepare() }
        #endif
        let uiTest = LaunchConfig.isUITest // always false in Release
        let defaults = LaunchConfig.appDefaults
        let ledger = CreditLedger(defaults: defaults)
        let sessions = SessionStore(persists: !uiTest)
        self.ledger = ledger
        self.sessions = sessions
        self.ladders = LadderStore(persists: !uiTest)
        self.profiles = ProfileStore(defaults: defaults)
        self.settings = AppSettings(defaults: defaults)
        self.vendorLedger = VendorLedger()
        #if DEBUG
        self.forgeryGuard = uiTest ? ForgeryGuard(now: { LaunchConfig.uiTestNow }) : ForgeryGuard()
        self.cloudTrust = uiTest ? UITestSupport.makeCloudTrust() : CloudKitTrust()
        #else
        self.forgeryGuard = ForgeryGuard()
        self.cloudTrust = CloudKitTrust()
        #endif
        self.store = CreditStore(ledger: ledger, observesTransactions: !uiTest && !Self.isUnitTestHost)
        let membership = Membership(mode: Self.membershipMode)
        self.membership = membership
        // Plans bought, redeemed or renewed arrive on the same transaction stream as the credit packs.
        self.store.onOtherTransaction = { await membership.refresh() }

        if LaunchConfig.isDemo {
            ledger.seed(balance: LaunchConfig.demoCredits)
            sessions.seed(DemoData.sessions())
            ladders.seed([LadderDemo.session()])
        }

        // One-time cleanup: clear any stale forgery lockout and purge queued
        // claims left by older builds (an unstable device id was wrongly flagging
        // a device's own targets as duplicates and locking the app). The "ran"
        // flag MUST live in the Keychain: in UserDefaults it resets on every
        // reinstall, which would turn delete-and-reinstall into a lockout bypass.
        Self.runUnlockMigrationIfNeeded(forgeryGuard: forgeryGuard, cloudTrust: cloudTrust)

        // Only a deliberate remote VOID applies a retroactive lockout now;
        // fragile duplicate checks warn instead (handled in CloudKitTrust).
        Self.wireRetroactiveForgery(cloudTrust: cloudTrust, forgeryGuard: forgeryGuard)

        #if DEBUG
        // After the unlock migration, which would otherwise clear a seeded
        // lockout / pending claim.
        if uiTest { UITestSupport.seed(self) }
        #endif
    }

    /// True while hosting SightQuickTests. The host's own Transaction.updates
    /// listener would race the tests' StoreKitTest purchases (and finish them
    /// first), so the host doesn't attach one. DEBUG-only.
    static var isUnitTestHost: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            && !LaunchConfig.isUITest
        #else
        false
        #endif
    }

    /// Screenshots, unit tests and ordinary UI tests sell and own nothing.
    static var membershipMode: Membership.Mode {
        #if DEBUG
        if LaunchConfig.isUITest {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-SQUITestMember") { return .member }
            return args.contains("-SQUITestStoreKit") ? .storeKitOnly : .off
        }
        #endif
        return isUnitTestHost || LaunchConfig.isDemo ? .off : .full
    }

    /// Installs the reconcile callback: only a remote VOID escalates the device
    /// lockout; a duplicate just warns.
    static func wireRetroactiveForgery(cloudTrust: CloudKitTrust, forgeryGuard: ForgeryGuard) {
        let guardRef = forgeryGuard
        cloudTrust.onRetroactiveForgery = { reason in
            if reason == .voided { guardRef.recordForgery() }
        }
    }

    static let unlockMigrationKey = "sq.migration.unlock.v2"

    /// The one-time v2 unlock cleanup (see `init`). Returns true if it ran.
    @discardableResult
    static func runUnlockMigrationIfNeeded(forgeryGuard: ForgeryGuard, cloudTrust: CloudKitTrust) -> Bool {
        guard (Keychain.int(unlockMigrationKey) ?? 0) == 0 else { return false }
        forgeryGuard.reset()
        cloudTrust.clearPending()
        Keychain.setInt(1, unlockMigrationKey)
        return true
    }
}

@main
@MainActor
struct SightQuickApp: App {
    @State private var env = AppEnvironment()
    // .utility gates: 10 launches / 7 days / 3 zeroed scopes.
    @StateObject private var rating = RatingManager(gates: .utility, defaults: LaunchConfig.appDefaults)

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(env.ledger)
                .environment(env.store)
                .environment(env.membership)
                .environment(env.sessions)
                .environment(env.ladders)
                .environment(env.profiles)
                .environment(env.settings)
                .environment(env.vendorLedger)
                .environment(env.forgeryGuard)
                .environment(env.cloudTrust)
                .environment(env.router)
                .environmentObject(rating)
                .task { rating.recordLaunch() }
                .tint(.sqOrange)
                .uiTestAnimationsOff()
        }
    }
}
