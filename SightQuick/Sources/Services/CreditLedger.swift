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

    /// Whether the balance covers a given credit cost (ladders cost more).
    func canAfford(_ cost: Int) -> Bool { balance >= cost }

    func grant(_ count: Int) {
        balance += count
        persist()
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
