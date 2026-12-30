import Foundation
import MillerSuite
import Testing
@testable import SightQuick

extension AppTests {
    @Suite("Miller Suite gating")
    @MainActor
    struct MembershipTests {
        let sb = Sandbox()
        private let prefix = "com.blainemiller.SightQuick.suite."

        @Test("Sells the five utility plans")
        func products() {
            #expect(Set(Membership.productIDs) == Set(["suite.monthly", "suite.yearly", "ultimate.monthly",
                                                       "ultimate.yearly", "ultimate.lifetime"].map { prefix + $0 }))
        }

        @Test("Every plan sold here makes a member; only Lifetime is lifetime")
        func ownPlans() {
            for id in Membership.productIDs {
                let grant = Membership.grant(ownProductIDs: [id], sharedCovers: false, sharedLifetime: false)
                #expect(grant.isMember, "\(id)")
                #expect(grant.isLifetime == id.hasSuffix(".lifetime"), "\(id)")
            }
        }

        @Test("Credit packs, game plans and other apps' ids are not membership")
        func others() {
            let ids: Set<String> = ["com.blainemiller.SightQuick.credits20", prefix + "playerwon.yearly",
                                    "com.blainemiller.Deepsi.suite.suite.yearly"]
            #expect(Membership.grant(ownProductIDs: ids, sharedCovers: false, sharedLifetime: false)
                    == Membership.Grant())
        }

        @Test("Nobody is sold what they have: a subscriber is only offered Lifetime, a Lifetime owner nothing")
        func owned() {
            for id in Membership.productIDs {
                #expect(!Membership.isOwned(id, isMember: false, isLifetime: false), "\(id)")
                #expect(Membership.isOwned(id, isMember: true, isLifetime: false) != id.hasSuffix(".lifetime"), "\(id)")
                #expect(Membership.isOwned(id, isMember: true, isLifetime: true), "\(id)")
            }
        }

        @Test("A verified shared entitlement that covers the app is enough")
        func shared() {
            #expect(Membership.grant(ownProductIDs: [], sharedCovers: true, sharedLifetime: false)
                    == Membership.Grant(isMember: true, isLifetime: false))
            #expect(Membership.grant(ownProductIDs: [], sharedCovers: true, sharedLifetime: true)
                    == Membership.Grant(isMember: true, isLifetime: true))
            #expect(Membership.grant(ownProductIDs: [], sharedCovers: false, sharedLifetime: true)
                    == Membership.Grant())
        }

        @Test("The bundled registry lists SightQuick as a utility and the root certificate ships")
        func bundled() throws {
            let catalog = try #require(Membership.catalog())
            #expect(catalog.family(of: Membership.bundleID) == .utility)
            #expect(Bundle.main.url(forResource: "AppleRootCA-G3", withExtension: "cer") != nil)
        }

        @Test("A member is never blocked for credits, but a lockout still applies")
        func pricing() {
            func p(_ ladder: Bool, locked: Bool = false) -> GeneratePricing {
                GeneratePricing(isLadder: ladder, balance: 0, isLocked: locked, lockoutText: "1h", isMember: true)
            }
            #expect(!p(false).isBlocked)
            #expect(!p(true).isBlocked)
            #expect(p(false, locked: true).isBlocked)
            #expect(p(false).buttonTitle == "Generate Target")
        }

        @Test("A member's target spends nothing")
        func noSpend() {
            let ledger = CreditLedger(defaults: sb.defaults)
            let before = ledger.balance
            #expect(ledger.spend(for: "MEMBER", cost: 0))
            #expect(ledger.balance == before)
            #expect(ledger.hasOpened("MEMBER"))
        }

        @Test("Nothing is offered or owned when the store is off")
        func off() async {
            let membership = Membership(mode: .off)
            await membership.start()
            #expect(!membership.isOffered)
            #expect(!membership.isMember)
        }
    }
}
