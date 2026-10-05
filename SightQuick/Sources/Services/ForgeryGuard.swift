import Foundation
import Observation
import SightKit

/// Per-device forgery tracking + escalating lockout. State lives in the Keychain
/// so it survives reinstall. The lockout blocks scanning, activating, and
/// generating targets (the rest of the app stays usable).
@MainActor
@Observable
final class ForgeryGuard {
    private let kCount = "sq.forgery.count"
    private let kUntil = "sq.forgery.until"
    private let kSeen = "sq.forgery.lastSeen"

    private(set) var forgeryCount: Int
    private(set) var lockoutUntil: Date?
    /// Clock seam (tests inject a fixed/advancing time). Production: `Date()`.
    private let now: () -> Date

    init(now: @escaping () -> Date = { Date() }) {
        self.now = now
        forgeryCount = Keychain.int(kCount) ?? 0
        if let t = Keychain.int(kUntil), t > 0 {
            lockoutUntil = Date(timeIntervalSince1970: Double(t))
        }
        noteActivity()
    }

    var isLocked: Bool {
        guard let until = lockoutUntil else { return false }
        return now() < until
    }

    var lockoutRemaining: TimeInterval {
        max(0, (lockoutUntil ?? .distantPast).timeIntervalSince(now()))
    }

    /// Records a forgery and applies the escalating cooldown. Returns the count.
    @discardableResult
    func recordForgery() -> Int {
        forgeryCount += 1
        let cooldown = LockoutPolicy.cooldown(forgeryCount: forgeryCount)
        if cooldown > 0 { lockoutUntil = now().addingTimeInterval(cooldown) }
        Keychain.setInt(forgeryCount, kCount)
        Keychain.setInt(Int(lockoutUntil?.timeIntervalSince1970 ?? 0), kUntil)
        return forgeryCount
    }

    /// Lockout uses an absolute date, so rolling the clock *back* only makes the
    /// lockout look further away. We still record the high-water time so a future
    /// online step can re-anchor; rolling the clock *forward* is the honest gap.
    func noteActivity() {
        let t = Int(now().timeIntervalSince1970)
        let seen = Keychain.int(kSeen) ?? t
        Keychain.setInt(max(t, seen), kSeen)
    }

    /// Human-readable remaining lockout, e.g. "6h 12m".
    var lockoutText: String {
        let s = Int(lockoutRemaining)
        if s <= 0 { return "" }
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(max(1, m))m"
    }

    /// Demo/test seam.
    func reset() {
        forgeryCount = 0
        lockoutUntil = nil
        Keychain.setInt(0, kCount)
        Keychain.setInt(0, kUntil)
    }
}
