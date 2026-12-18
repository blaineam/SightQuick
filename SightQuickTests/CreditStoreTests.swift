import Foundation
import Testing
import StoreKit
import StoreKitTest
@testable import SightQuick

extension AppTests {
    /// StoreKit 2 credit packs against the local Products.storekit config —
    /// no App Store, no real account.
    @Suite("Credit store (StoreKitTest)")
    @MainActor
    struct CreditStoreTests {
        let sb = Sandbox()

        private func session() throws -> SKTestSession {
            let url = try #require(TestBundle.bundle.url(forResource: "Products", withExtension: "storekit"))
            let s = try SKTestSession(contentsOf: url)
            s.disableDialogs = true
            s.resetToDefaultState()
            s.clearTransactions()
            return s
        }

        /// Polls (bounded) for an async StoreKit side effect.
        private func eventually(_ timeout: Duration = .seconds(10), _ condition: () -> Bool) async -> Bool {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: timeout)
            while clock.now < deadline {
                if condition() { return true }
                try? await Task.sleep(for: .milliseconds(50))
            }
            return condition()
        }

        private func storekitProductIDs() throws -> Set<String> {
            let url = try #require(TestBundle.bundle.url(forResource: "Products", withExtension: "storekit"))
            let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            let products = (json["products"] as? [[String: Any]]) ?? []
            return Set(products.compactMap { $0["productID"] as? String })
        }

        @Test("Every product in Products.storekit maps to a credit amount, and vice versa")
        func productTable() throws {
            #expect(try storekitProductIDs() == Set(CreditStore.creditAmounts.keys))
            #expect(CreditStore.creditAmounts["com.blainemiller.SightQuick.credits1"] == 1)
            #expect(CreditStore.creditAmounts["com.blainemiller.SightQuick.credits5"] == 5)
            #expect(CreditStore.creditAmounts["com.blainemiller.SightQuick.credits20"] == 20)
        }

        @Test("load() fetches all three packs, cheapest first")
        func load() async throws {
            let s = try session(); _ = s
            let store = CreditStore(ledger: CreditLedger(defaults: sb.defaults))
            await store.load()
            #expect(store.lastError == nil)
            #expect(store.available.map(\.id) == [
                "com.blainemiller.SightQuick.credits1",
                "com.blainemiller.SightQuick.credits5",
                "com.blainemiller.SightQuick.credits20",
            ])
            #expect(store.available.map { store.credits(for: $0) } == [1, 5, 20])
        }

        // NOTE: `Product.purchase()` can't be driven from a hosted unit test on
        // iOS 27 — with no foreground scene StoreKit waits forever for a UI
        // anchor ("Could not find a UI anchor"). The grant path is exercised via
        // SKTestSession.buyProduct, which delivers through Transaction.updates —
        // the same listener that handles Ask-to-Buy approvals, interrupted
        // purchases, and purchases made on another device.

        @Test("A purchase delivered via Transaction.updates grants its credits once and is finished")
        func updatesGrant() async throws {
            let s = try session()
            let ledger = CreditLedger(defaults: sb.defaults)
            let store = CreditStore(ledger: ledger)
            let before = ledger.balance
            // `updates` does not replay: let the listener task reach its first await before a purchase is delivered (a slow
            // machine, like the QA guest, otherwise delivers it first and the transaction is never seen).
            try await Task.sleep(for: .seconds(1))
            _ = try await s.buyProduct(identifier: "com.blainemiller.SightQuick.credits5")
            #expect(await eventually { ledger.balance == before + 5 },
                    "updates listener never granted (balance \(ledger.balance))")
            // Finished → nothing left for a later pass to re-grant.
            var finished = false
            for _ in 0..<100 {
                var unfinished = 0
                for await _ in Transaction.unfinished { unfinished += 1 }
                if unfinished == 0 { finished = true; break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(finished, "transaction left unfinished")
            // A second, different pack grants its own amount only.
            _ = try await s.buyProduct(identifier: "com.blainemiller.SightQuick.credits20")
            #expect(await eventually { ledger.balance == before + 25 })
            #expect(ledger.balance == before + 25)
            withExtendedLifetime(store) {}
        }
    }
}
