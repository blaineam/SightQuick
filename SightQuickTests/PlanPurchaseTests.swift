import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import SightQuick

extension AppTests {
    /// Each plan this app sells, bought against the test plans in Suite.storekit.
    @Suite("Every plan bought, and found again")
    @MainActor
    struct PlanPurchaseTests {
        /// A fresh `Membership` knows nothing, so what it finds is what Restore and the next launch find.
        private func membership(until member: Bool) async throws -> Membership {
            var found = Membership(mode: .storeKitOnly)
            for _ in 0..<100 {
                await found.refresh()
                if found.isMember == member { break }
                try await Task.sleep(for: .milliseconds(100))
                found = Membership(mode: .storeKitOnly)
            }
            return found
        }

        @Test("Each of the five plans unlocks unlimited targets, is found by a fresh launch, and ends when cleared")
        func everyPlan() async throws {
            let url = try #require(TestBundle.bundle.url(forResource: "Suite", withExtension: "storekit"))
            let session = try SKTestSession(contentsOf: url)
            session.disableDialogs = true
            session.resetToDefaultState()
            session.clearTransactions()
            defer { session.clearTransactions() }

            for id in Membership.productIDs {
                _ = try await session.buyProduct(identifier: id)
                let bought = try await membership(until: true)
                #expect(bought.isMember, "\(id)")
                #expect(bought.isLifetime == id.hasSuffix(".lifetime"), "\(id)")
                session.clearTransactions()
                let cleared = try await membership(until: false)
                #expect(!cleared.isMember, "\(id) after clearing")
            }
        }
    }
}
