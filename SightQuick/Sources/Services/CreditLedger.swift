import Foundation
import Observation

/// Tracks the user's print-credit balance and which target serials have been
/// "opened" (consumed) as sessions. One credit = one new serialized target =
/// one zeroing session. The first target is free.
@MainActor
@Observable
final class CreditLedger {
    private let defaults: UserDefaults
    private let balanceKey = "sq.credits.balance"
    private let freeGrantedKey = "sq.credits.freeGranted"
    private let openedKey = "sq.credits.openedSerials"

    var balance: Int
    private(set) var openedSerials: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Grant one free credit on first launch.
        if !defaults.bool(forKey: freeGrantedKey) {
            defaults.set(true, forKey: freeGrantedKey)
            defaults.set(1, forKey: balanceKey)
        }
        balance = defaults.integer(forKey: balanceKey)
        openedSerials = Set(defaults.stringArray(forKey: openedKey) ?? [])
    }

    var canGenerate: Bool { balance > 0 }

    func grant(_ count: Int) {
        balance += count
        persist()
    }

    /// Spends one credit to open a new target serial. Returns false if broke.
    @discardableResult
    func spend(for serial: String) -> Bool {
        guard balance > 0 else { return false }
        balance -= 1
        openedSerials.insert(serial)
        persist()
        return true
    }

    func hasOpened(_ serial: String) -> Bool { openedSerials.contains(serial) }

    private func persist() {
        defaults.set(balance, forKey: balanceKey)
        defaults.set(Array(openedSerials), forKey: openedKey)
    }

    /// Demo/screenshot seam — sets the balance without touching free-grant state.
    func seed(balance value: Int) {
        balance = value
        persist()
    }
}
