import Foundation
import Testing
@testable import SightQuick

extension AppTests {
    @Suite("Credit ledger")
    @MainActor
    struct CreditLedgerTests {
        let sb = Sandbox()

        @Test("Fresh install grants exactly one free credit, once")
        func freeCreditOnce() {
            let ledger = CreditLedger(defaults: sb.defaults)
            #expect(ledger.balance == 1)
            #expect(ledger.canGenerate)
            #expect(ledger.spend(for: "S1"))
            #expect(ledger.balance == 0)
            // "Reinstall": a new ledger over the same Keychain must not regrant.
            let again = CreditLedger(defaults: sb.defaults)
            #expect(again.balance == 0)
            #expect(!again.canGenerate)
        }

        @Test("Migrates a pre-Keychain UserDefaults ledger without adding the free credit")
        func migratesFromDefaults() {
            sb.defaults.set(true, forKey: "sq.credits.freeGranted")
            sb.defaults.set(7, forKey: "sq.credits.balance")
            sb.defaults.set(["A", "B"], forKey: "sq.credits.openedSerials")
            let ledger = CreditLedger(defaults: sb.defaults)
            #expect(ledger.balance == 7)
            #expect(ledger.openedSerials == ["A", "B"])
            #expect(ledger.hasOpened("A"))
            // Migration is one-shot: later UserDefaults edits are ignored.
            sb.defaults.set(999, forKey: "sq.credits.balance")
            #expect(CreditLedger(defaults: sb.defaults).balance == 7)
        }

        @Test("Migration of a spent-out UserDefaults ledger stays at zero")
        func migratesZero() {
            sb.defaults.set(true, forKey: "sq.credits.freeGranted")
            sb.defaults.set(0, forKey: "sq.credits.balance")
            #expect(CreditLedger(defaults: sb.defaults).balance == 0)
        }

        @Test("spend fails when broke and leaves balance and serials unchanged")
        func spendWhenBroke() {
            let ledger = CreditLedger(defaults: sb.defaults)
            #expect(ledger.spend(for: "first"))
            #expect(!ledger.spend(for: "second"))
            #expect(ledger.balance == 0)
            #expect(!ledger.hasOpened("second"))
            #expect(ledger.hasOpened("first"))
        }

        @Test("A ladder costs 2: one credit can't afford it, two can")
        func ladderCost() {
            let ledger = CreditLedger(defaults: sb.defaults)
            #expect(!ledger.canAfford(2))
            #expect(!ledger.spend(for: "L", cost: 2))
            #expect(ledger.balance == 1)
            ledger.grant(1)
            #expect(ledger.canAfford(2))
            #expect(ledger.spend(for: "L", cost: 2))
            #expect(ledger.balance == 0)
            #expect(ledger.hasOpened("L"))
        }

        @Test("Balance and opened serials persist across instances (reinstall)")
        func persists() {
            let ledger = CreditLedger(defaults: sb.defaults)
            ledger.grant(20)
            ledger.spend(for: "X")
            ledger.spend(for: "Y", cost: 2)
            let reloaded = CreditLedger(defaults: sb.defaults)
            #expect(reloaded.balance == 18)
            #expect(reloaded.openedSerials == ["X", "Y"])
        }

        @Test("seed sets the balance without re-triggering the free grant")
        func seed() {
            let ledger = CreditLedger(defaults: sb.defaults)
            ledger.seed(balance: 12)
            #expect(CreditLedger(defaults: sb.defaults).balance == 12)
        }

        @Test("A StoreKit transaction grants once; re-delivery is ignored")
        func grantOnce() {
            let ledger = CreditLedger(defaults: sb.defaults)
            #expect(ledger.grantOnce(5, transactionID: 42))
            #expect(!ledger.grantOnce(5, transactionID: 42))
            #expect(ledger.balance == 6)
            // Survives a reload (the processed set lives in the Keychain).
            #expect(!CreditLedger(defaults: sb.defaults).grantOnce(5, transactionID: 42))
            #expect(ledger.grantOnce(5, transactionID: 43))
        }

        @Test("Only a bought pack counts as paid, never the free target; it stays so once the credits are spent")
        func hasBought() {
            let ledger = CreditLedger(defaults: sb.defaults)
            #expect(!ledger.hasBought)
            #expect(ledger.spend(for: "S1"))
            #expect(!ledger.hasBought)
            ledger.grantOnce(1, transactionID: 9)
            #expect(ledger.spend(for: "S2"))
            #expect(ledger.hasBought)
        }

        @Test("A refund claws back once and never below zero")
        func revokeOnce() {
            let ledger = CreditLedger(defaults: sb.defaults)
            ledger.grantOnce(5, transactionID: 7)
            #expect(ledger.revokeOnce(5, transactionID: 7))
            #expect(ledger.balance == 1)
            #expect(!ledger.revokeOnce(5, transactionID: 7))
            // Clamped at zero.
            ledger.grantOnce(5, transactionID: 8)
            #expect(ledger.spend(for: "a", cost: 5))
            #expect(ledger.revokeOnce(5, transactionID: 8))
            #expect(ledger.balance == 0)
        }

        @Test("A transaction that arrives already revoked (never granted here) takes nothing back")
        func revokeWithoutGrant() {
            let ledger = CreditLedger(defaults: sb.defaults)
            #expect(!ledger.revokeOnce(5, transactionID: 99))
            #expect(ledger.balance == 1)
        }
    }
}
