import Foundation
import Observation

/// Tracks the user's print-credit balance and which target serials have been
/// opened. One credit = one new serialized target = one zeroing session. The
/// first target is free.
///
/// Stored in the **Keychain** so deleting and reinstalling the app doesn't reset
/// the balance or re-grant the free target. (Scanning is always free — the
/// credit pays for generating a target, not for scanning one.)
@MainActor
@Observable
final class CreditLedger {
    private let kBalance = "sq.credits.balance"
    private let kFree = "sq.credits.freeGranted"
    private let kOpened = "sq.credits.openedSerials"
    private let kProcessed = "sq.credits.processedTx"

    var balance: Int
    private(set) var openedSerials: Set<String>

    /// `defaults` is where pre-Keychain builds kept the ledger (migration source).
    init(defaults: UserDefaults = .standard) {
        // First run on the Keychain-backed ledger: migrate any prior
        // UserDefaults state, else grant the one free target.
        if !Keychain.bool(kFree) {
            if defaults.bool(forKey: kFree) {
                Keychain.setInt(defaults.integer(forKey: kBalance), kBalance)
                if let arr = defaults.stringArray(forKey: kOpened) {
                    Keychain.setString(arr.joined(separator: ","), kOpened)
                }
            } else {
                Keychain.setInt(1, kBalance) // first target free
            }
            Keychain.setBool(true, kFree)
        }
        balance = Keychain.int(kBalance) ?? 0
        openedSerials = Set((Keychain.string(kOpened) ?? "")
            .split(separator: ",").map(String.init))
    }

    var canGenerate: Bool { balance > 0 }

    /// Whether a credit pack was ever bought on this device (the free first target is not a purchase).
    var hasBought: Bool { (Keychain.string(kProcessed) ?? "").split(separator: ",").contains { $0.hasPrefix("g") } }

    /// Whether the balance covers a given credit cost (ladders cost more).
    func canAfford(_ cost: Int) -> Bool { balance >= cost }

    func grant(_ count: Int) {
        balance += count
        persist()
    }

    /// Grants a StoreKit transaction's credits at most once (re-delivery after a
    /// crash between grant and `finish()` must not pay out twice).
    @discardableResult
    func grantOnce(_ count: Int, transactionID: UInt64) -> Bool {
        guard markProcessed("g\(transactionID)") else { return false }
        grant(count)
        return true
    }

    /// Claws back a refunded/revoked purchase's credits (once, never below zero) —
    /// only if THIS ledger actually granted that transaction. A transaction that
    /// arrives already revoked (e.g. bought on another device, refunded before it
    /// was delivered here) was never paid out, so there is nothing to take back.
    @discardableResult
    func revokeOnce(_ count: Int, transactionID: UInt64) -> Bool {
        let granted = (Keychain.string(kProcessed) ?? "").split(separator: ",").contains("g\(transactionID)")
        guard markProcessed("r\(transactionID)"), granted else { return false }
        balance = max(0, balance - count)
        persist()
        return true
    }

    /// Records `tag` as handled; false if it already was. Keeps the last 200.
    private func markProcessed(_ tag: String) -> Bool {
        var seen = (Keychain.string(kProcessed) ?? "").split(separator: ",").map(String.init)
        guard !seen.contains(tag) else { return false }
        seen.append(tag)
        Keychain.setString(seen.suffix(200).joined(separator: ","), kProcessed)
        return true
    }

    /// Spends `cost` credits to open a new target serial. Returns false if broke.
    @discardableResult
    func spend(for serial: String, cost: Int = 1) -> Bool {
        guard balance >= cost else { return false }
        balance -= cost
        openedSerials.insert(serial)
        persist()
        return true
    }

    func hasOpened(_ serial: String) -> Bool { openedSerials.contains(serial) }

    private func persist() {
        Keychain.setInt(balance, kBalance)
        Keychain.setString(openedSerials.joined(separator: ","), kOpened)
    }

    /// Demo/screenshot seam — sets the balance without touching free-grant state.
    func seed(balance value: Int) {
        balance = value
        persist()
    }
}
