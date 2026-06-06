import Foundation

/// Why a scanned target was rejected as abusive. All three escalate the
/// per-device forgery lockout; only non-counterfeit reasons (valid signature)
/// can be attributed to a trusted vendor.
public enum ForgeryReason: String, Sendable, Codable, Equatable {
    case counterfeit   // invalid signature — never minted by SightQuick
    case voided        // a genuine serial SightQuick remotely revoked
    case duplicate     // a genuine serial already claimed on another device

    public var title: String {
        switch self {
        case .counterfeit: "Counterfeit target"
        case .voided: "Voided target"
        case .duplicate: "Already-used target"
        }
    }

    public var message: String {
        switch self {
        case .counterfeit: "This isn't a genuine SightQuick target. Using forged targets repeatedly will lock SightQuick for longer and longer."
        case .voided: "This target has been voided by SightQuick and can no longer be used."
        case .duplicate: "This target was already activated on another device. Each target works once."
        }
    }

    /// Counterfeits carry an untrusted payload, so they can't be blamed on a vendor.
    public var attributableToVendor: Bool { self != .counterfeit }
}

/// The escalating lockout schedule applied after repeated forgeries on a device.
/// Pure and unit-tested.
public enum LockoutPolicy {
    public static let cap: TimeInterval = 2_592_000 // 30 days

    /// Cooldown (seconds) imposed after the `n`-th forgery (1-based).
    /// 1 → warning only; 2 → 1h; 3 → 6h; 4 → 24h; then ×4 each, capped at 30 days.
    public static func cooldown(forgeryCount n: Int) -> TimeInterval {
        switch n {
        case ..<2: return 0          // first forgery: warn, no lock
        case 2: return 3_600         // 1 hour
        case 3: return 21_600        // 6 hours
        case 4: return 86_400        // 24 hours
        default:
            let value = 86_400.0 * pow(4.0, Double(n - 4)) // 5→4d, 6→16d, …
            return min(value, cap)
        }
    }
}
