import SwiftUI

/// Owns the app's long-lived stores and seeds demo state for screenshots.
@MainActor
@Observable
final class AppEnvironment {
    let ledger: CreditLedger
    let store: CreditStore
    let sessions: SessionStore
    let ladders = LadderStore()
    let profiles: ProfileStore
    let settings = AppSettings()
    let vendorLedger = VendorLedger()
    let forgeryGuard = ForgeryGuard()
    let cloudTrust: CloudKitTrust
    let router = Router()

    init() {
        let ledger = CreditLedger()
        let sessions = SessionStore()
        self.ledger = ledger
        self.sessions = sessions
        self.profiles = ProfileStore()
        self.store = CreditStore(ledger: ledger)
        self.cloudTrust = CloudKitTrust()

        if LaunchConfig.isDemo {
            ledger.seed(balance: LaunchConfig.demoCredits)
            sessions.seed(DemoData.sessions())
            ladders.seed([LadderDemo.session()])
        }

        // A queued claim that reconciles to voided/duplicate retroactively
        // penalizes the device.
        let guardRef = forgeryGuard
        cloudTrust.onRetroactiveForgery = { _ in guardRef.recordForgery() }
    }
}

@main
@MainActor
struct SightQuickApp: App {
    @State private var env = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(env.ledger)
                .environment(env.store)
                .environment(env.sessions)
                .environment(env.ladders)
                .environment(env.profiles)
                .environment(env.settings)
                .environment(env.vendorLedger)
                .environment(env.forgeryGuard)
                .environment(env.cloudTrust)
                .environment(env.router)
                .tint(.sqOrange)
        }
    }
}
