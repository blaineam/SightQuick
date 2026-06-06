import Foundation
import Observation

/// Tracks which vendor target serials this device has activated (claimed), in
/// the Keychain so a reinstall can't re-activate the same sheet. This is the
/// offline single-use-per-device guarantee.
@MainActor
@Observable
final class VendorLedger {
    private let kClaimed = "sq.vendor.claimed"
    private(set) var claimed: Set<String>

    init() {
        claimed = Set((Keychain.string(kClaimed) ?? "")
            .split(separator: ",").map(String.init))
    }

    func isClaimed(_ serial: String) -> Bool { claimed.contains(serial) }

    func claim(_ serial: String) {
        claimed.insert(serial)
        Keychain.setString(claimed.joined(separator: ","), kClaimed)
    }
}
